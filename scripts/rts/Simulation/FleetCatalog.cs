using System;
using System.Collections.Generic;
using System.Numerics;
using System.Text.Json;

namespace ProjectWar.Fleet;

// Only the six authored hulls used for this experiment. Resource IO belongs to the
// caller so the exact same loader works in an exported scene and in a .NET process.
public enum RoundKind { Shell, Beam, Missile }

public readonly record struct Barrel(Vector2 Local, float Alternate);
public sealed record Mount(string Bone, Vector2 Pivot, float Rest, float Arc, Barrel[] Barrels,
    RoundKind Kind, bool Yellow, float Lock, float Tracking, float TurnRate,
    float Blast, float Inner, float Edge, bool SmoothEdge, float Durability, float Transfer, bool BelowHull, bool HasSprite,
    float Damage, float Range, float Speed, float Spread, int Magazine, float Reload,
    float[] Times, float Cooldown, int Count, int Index);
public sealed record Design(string Id, string Kit, int Slot, float Health, float Speed,
    float Turn, float Radius, float HalfHull, int Hangar, float Shield, Mount[] Guns);

public static class FleetCatalog
{
    public static Design[] Read(Func<string, string> read, bool carriers = false, bool groundSquads = false)
    {
        var specs = new[] {
            (carriers ? "PegasusClass" : "SalamisClass","standard",1),
            (carriers ? "ChivvayClass" : "MusaiClass","standard",1),
            ("RGM_79","machine_gun",3), ("MS_06F","machine_gun",1),
            groundSquads ? ("RGM_79","beam_spray",1) : ("FF_S3","standard",1), ("Gattle","standard",1)
        };
        var result = new Design[specs.Length];
        for (int k = 0; k < specs.Length; k++)
        {
            var (id, kit, slot) = specs[k];
            using var json = JsonDocument.Parse(read($"data/units/{id}.json"));
            var variants = json.RootElement.GetProperty("variants");
            var primary = variants[0];
            var variant = primary;
            foreach (var v in variants.EnumerateArray())
                if (v.GetProperty("id").GetString() == kit)
                    variant = v.TryGetProperty("overrides", out var changes) ? changes : v;
            var unit = primary.GetProperty("unit");
            var mobility = unit.GetProperty("mobility");
            var slots = variant.GetProperty("weapons");
            if (groundSquads && k is 2 or 3) slot = variant.GetProperty("main_slots")[1].GetInt32();
            var mounts = new List<Mount>();
            for (int i = 0; i < slots.GetArrayLength(); i++)
            {
                bool selected = k < 2 ? i > 0 : (k < 4 || (groundSquads && k == 4) ? i == slot : i is 1 or 3);
                if (!selected) continue;
                string path = slots[i].GetProperty("$resource").GetString()!;
                using var data = JsonDocument.Parse(read(path["res://".Length..]));
                slots[i].TryGetProperty("overrides", out var patch);
                AddWeapon(data.RootElement, patch, unit, mounts, k < 2);
            }
            if (mounts.Count == 0) throw new InvalidOperationException($"No batteries for {id}");
            int hangar = 0;
            if (unit.TryGetProperty("hangars",out var bays))
                foreach (var bay in bays.EnumerateArray()) hangar += bay.GetProperty("capacity").GetInt32();
            result[k] = new Design(id, kit, slot, unit.GetProperty("stats").GetProperty("hp").GetSingle(),
                mobility.GetProperty("moveSpeed").GetSingle() * 2.4f,
                mobility.GetProperty("moveRotateSpeed").GetSingle() * 0.01f,
                k < 2 ? (carriers ? 76 : 48) : groundSquads ? 40 : k < 4 ? 30 : 18, k < 2 ? 118 : 0, hangar,
                Number(unit.GetProperty("shield"), "hp"), mounts.ToArray());
        }
        return result;
    }

    private static float Number(JsonElement o, string field, float fallback = 0) =>
        o.ValueKind == JsonValueKind.Object && o.TryGetProperty(field, out var x) && x.ValueKind == JsonValueKind.Number
            ? x.GetSingle() : fallback;

    private static void AddWeapon(JsonElement w, JsonElement patch, JsonElement unit, List<Mount> output, bool ship)
    {
        var tuning = w.GetProperty("tuning");
        var projectile = w.GetProperty("projectile");
        bool missile = w.GetProperty("category").GetString() == "missile";
        var kind = missile ? RoundKind.Missile :
            w.GetProperty("type").GetString() == "beam" ? RoundKind.Beam : RoundKind.Shell;
        bool yellow = projectile.GetProperty("texture").GetString()!.Contains("Yellow",StringComparison.OrdinalIgnoreCase);
        float Field(string key) => Number(patch,key,Number(w,key));
        var range = Field("explosionRadius");
        w.TryGetProperty("nativePayload",out var payload);
        float edge = Number(patch,"explosionEdgeMultiplier",Number(w,"explosionEdgeMultiplier",-1));
        var tracking = Number(projectile,"trackingSeconds",missile ? 1.5f : 0);
        const float degrees = MathF.PI / 180;
        var times = new List<float>();
        float cooldown = Number(tuning, "interval");
        if (w.TryGetProperty("turretTiming", out var clock))
        {
            foreach (var offset in clock.GetProperty("offsets").EnumerateArray()) times.Add(offset.GetSingle());
            cooldown = Number(clock, "cooldown", cooldown);
        }
        else if (w.TryGetProperty("burst", out var burst))
        {
            for (int n = 0; n < Number(burst,"count"); n++) times.Add(n * Number(burst,"interval"));
            cooldown = Number(burst, "cooldown", cooldown);
        }
        if (times.Count == 0) times.Add(0);
        float[] sequence = times.ToArray();
        var muzzle = w.GetProperty("muzzle");
        int count = muzzle.TryGetProperty("mounts", out var all) ? all.GetArrayLength() : 1;
        // A repeated bone describes several barrels on one station. The salvo
        // times already contain each round, so don't repeat the entire sequence.
        var groups = new Dictionary<string, List<Barrel>>();
        bool fixedMounts = clock.ValueKind == JsonValueKind.Object &&
            clock.TryGetProperty("fixedMounts",out var fixedFlag) && fixedFlag.GetBoolean();
        for (int i = 0; i < count; i++)
        {
            var socket = all.ValueKind == JsonValueKind.Array ? all[i] : muzzle;
            string key = ship ? socket.GetProperty("bone").GetString()! : "";
            string group = !ship || fixedMounts ? $"{key}#{i}" : key;
            if (!groups.TryGetValue(group,out var ports)) groups.Add(group,ports = new());
            Vector2 offset = socket.TryGetProperty("offset", out var pos) ?
                new Vector2(Number(pos,"y"), Number(pos,"x")) : new Vector2(34, 14);
            ports.Add(new(offset,Number(socket,"alternatingOffsetX")));
        }
        int index = 0;
        foreach (var (key,barrels) in groups)
        {
            string bone = key.Split('#')[0];
            Vector2 pivot = default;
            float rest = 0, arc = MathF.PI, durability = 0, transfer = 1;
            bool below = false, hasSprite = false;
            if (ship)
            {
                var part = unit.GetProperty("skeleton").GetProperty("overrides").GetProperty(bone);
                pivot = new Vector2(Number(part,"y"),Number(part,"x"));
                foreach (var t in unit.GetProperty("vehicleController").GetProperty("turrets").EnumerateArray())
                {
                    if (t.GetProperty("bone").GetString() != bone) continue;
                    durability = Number(t,"hp");
                    transfer = Number(t,"damageToHull",1);
                    below = t.TryGetProperty("visual",out var visual) &&
                        visual.TryGetProperty("belowHull",out var bottom) && bottom.GetBoolean();
                    hasSprite = visual.ValueKind==JsonValueKind.Object &&
                        visual.TryGetProperty("separateSprite",out var separate) && separate.GetBoolean();
                    rest = Number(t,"idleDir") * degrees;
                    arc = Number(t,"arc",180) * degrees;
                    break;
                }
            }
            output.Add(new Mount(bone, pivot, rest, arc, barrels.ToArray(), kind, yellow,
                Field("lockSeconds"),tracking,Number(projectile,"homingTurnRate"),
                range,Math.Min(range,Field("explosionInnerRadius")),
                edge>=0 ? Math.Min(edge,1) : Number(payload,"ProjectileBlastDamageModifier",.2f),
                edge>=0,durability,transfer,below,hasSprite,
                Field("damage"), tuning.GetProperty("range").GetSingle(),
                tuning.GetProperty("speed").GetSingle(), Number(projectile,"spreadDegrees") * degrees,
                (int)Number(tuning,"magazine"), Number(tuning,"reload"), sequence, cooldown, groups.Count, index++));
        }
    }
}
