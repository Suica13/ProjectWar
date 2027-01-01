using System;
using System.Collections.Generic;
using System.Numerics;
using System.Text.Json;

namespace ProjectWar.Fleet;

// Only the six authored hulls used for this experiment. Resource IO belongs to the
// caller so the exact same loader works in an exported scene and in a .NET process.
public enum RoundKind { Shell, Beam, Missile }

public sealed record Mount(Vector2 Pivot, Vector2 Muzzle, float Alternate, RoundKind Kind,
    float Damage, float Range, float Speed, float Spread, int Magazine, float Reload,
    float[] Times, float Cooldown, int Count, int Index);
public sealed record Design(string Id, string Kit, int Slot, float Health, float Speed,
    float Turn, float Radius, float HalfHull, int Hangar, Mount[] Guns);

public static class FleetCatalog
{
    public static Design[] Read(Func<string, string> read, bool carriers = false)
    {
        var specs = new[] {
            (carriers ? "PegasusClass" : "SalamisClass","standard",1),
            (carriers ? "ChivvayClass" : "MusaiClass","standard",1),
            ("RGM_79","machine_gun",3), ("MS_06F","machine_gun",1),
            ("FF_S3","standard",1), ("Gattle","standard",1)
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
            var mounts = new List<Mount>();
            for (int i = 0; i < slots.GetArrayLength(); i++)
            {
                bool selected = k < 2 ? i > 0 : (k < 4 ? i == slot : i is 1 or 3);
                if (!selected) continue;
                string path = slots[i].GetProperty("$resource").GetString()!;
                using var data = JsonDocument.Parse(read(path["res://".Length..]));
                AddWeapon(data.RootElement, unit.GetProperty("skeleton"), mounts, k < 2);
            }
            if (mounts.Count == 0) throw new InvalidOperationException($"No batteries for {id}");
            int hangar = 0;
            if (unit.TryGetProperty("hangars",out var bays))
                foreach (var bay in bays.EnumerateArray()) hangar += bay.GetProperty("capacity").GetInt32();
            result[k] = new Design(id, kit, slot, unit.GetProperty("stats").GetProperty("hp").GetSingle(),
                mobility.GetProperty("moveSpeed").GetSingle() * 2.4f,
                mobility.GetProperty("moveRotateSpeed").GetSingle() * 0.01f,
                k < 2 ? (carriers ? 76 : 48) : k < 4 ? 30 : 18, k < 2 ? 118 : 0, hangar, mounts.ToArray());
        }
        return result;
    }

    private static float Number(JsonElement o, string field, float fallback = 0) =>
        o.ValueKind == JsonValueKind.Object && o.TryGetProperty(field, out var x) && x.ValueKind == JsonValueKind.Number
            ? x.GetSingle() : fallback;

    private static void AddWeapon(JsonElement w, JsonElement bones, List<Mount> output, bool ship)
    {
        var tuning = w.GetProperty("tuning");
        string id = w.GetProperty("id").GetString()!;
        var kind = w.GetProperty("type").GetString() == "beam" ? RoundKind.Beam :
            id.Contains("DoubleMS") || id.EndsWith("_MS") || id.EndsWith("_AMS") ? RoundKind.Missile : RoundKind.Shell;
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
        for (int i = 0; i < count; i++)
        {
            var socket = all.ValueKind == JsonValueKind.Array ? all[i] : muzzle;
            Vector2 pivot = default;
            if (ship)
            {
                var part = bones.GetProperty("overrides").GetProperty(socket.GetProperty("bone").GetString()!);
                // Project War bones measure forward on Y and starboard on X.
                pivot = new Vector2(Number(part, "y"), Number(part, "x"));
            }
            Vector2 offset = socket.TryGetProperty("offset", out var pos) ?
                new Vector2(Number(pos,"y"), Number(pos,"x")) : new Vector2(34, 14);
            output.Add(new Mount(pivot, offset, Number(socket,"alternatingOffsetX"), kind,
                w.GetProperty("damage").GetSingle(), tuning.GetProperty("range").GetSingle(),
                tuning.GetProperty("speed").GetSingle(), Number(w.GetProperty("projectile"),"spreadDegrees") * MathF.PI / 180,
                (int)Number(tuning,"magazine"), Number(tuning,"reload"), sequence, cooldown, count, i));
        }
    }
}
