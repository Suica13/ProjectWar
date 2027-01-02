using System;
using Godot;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// Loadout compilation is a main-thread boundary. Shallow copies are deliberate:
// never mutate the catalog, another actor or a projectile already in flight.
public partial class WarWeaponController
{
    private const string ResourceTool = "Common_MultiTool";
    private static bool Sniper(GDictionary gun) => Text(gun, "category") == "sniper" ||
        Text(gun, "template").StartsWith("sniper_", StringComparison.Ordinal);

    private static int BeamMagazine(string kind) => kind switch
    {
        "beam_rifle_single" or "beam_rifle_charge" => 25,
        "beam_gun_single" or "beam_spray" or "beam_spray_gun" => 40,
        _ => 0
    };

    public int beam_reserve_limit(GDictionary gun) =>
        Text(gun, "type") != "beam" ? 0 : Sniper(gun) ? 15 : BeamMagazine(Text(gun, "template"));

    public int magazine_capacity(GDictionary gun)
    {
        if (gun.ContainsKey("turretTiming") && Flag(gun, "infiniteAmmo")) return 0;
        string id = Text(gun, "id");
        if (id == ResourceTool) return Math.Max(10, (int)Number(gun, "ammoCapacity", 1000));
        if (Text(gun, "type") is "melee" or "welder" || id == "none") return 0;
        if (gun.TryGetValue("ammoCapacity", out var ammo)) return Math.Max(1, ammo.AsInt32());
        if (Sniper(gun)) return Text(gun, "type") == "beam" ? 15 : 5;
        string kind = Text(gun, "template");
        int beam = kind == "beam_shotgun" ? 15 : BeamMagazine(kind);
        if (beam > 0) return beam;
        using var tune = Child(gun, "tuning");
        int magazine = tune == null ? 0 : (int)Number(tune, "magazine", 0);
        if (magazine > 0) return magazine;
        using var fire = Child(gun, "mortar") ?? Child(gun, "volley") ?? Child(gun, "burst");
        return Math.Max(10, fire == null ? 1 : (int)Number(fire, "count", 1));
    }

    public int initial_reserve(GDictionary gun)
    {
        if (Text(gun, "id") == ResourceTool) return 0;
        if (gun.TryGetValue("reserveAmmo", out var available)) return Math.Max(0, available.AsInt32());
        int limit = beam_reserve_limit(gun);
        if (limit > 0) return limit;
        int loaded = magazine_capacity(gun);
        using var heat = Child(gun, "heat");
        if (heat != null && Text(gun, "energyMode") != "hybrid") return loaded;
        return loaded * (gun.ContainsKey("mortar") ? 3 : 5);
    }

    public int cannon_mode(GDictionary gun)
    {
        if (Text(gun, "category") != "cannon" || Text(gun, "type") != "shell" ||
            gun.ContainsKey("mortar") || gun.ContainsKey("airBomb")) return -1;
        using var shell = Child(gun, "projectile");
        if (shell == null) return -1;
        return Flag(shell, "groundTarget") || Flag(shell, "explodeAtTarget") ? 1 : 0;
    }

    public GDictionary cannon_variant(GDictionary current, GDictionary original, double radius)
    {
        int mode = cannon_mode(current);
        if (mode < 0) return current;
        bool arc = mode == 0;
        if (cannon_mode(original) == 1 - mode) return original;
        var next = original.Duplicate();
        using var shell = Child(original, "projectile");
        using var projectile = shell!.Duplicate();
        next["projectile"] = projectile;
        projectile["groundTarget"] = projectile["noCollision"] = arc;
        projectile["explodeAtTarget"] = false;
        if (!arc || radius > 0) return next;
        next["explosionRadius"] = 90.0;
        next["explosionInnerRadius"] = 45.0;
        if (original.TryGetValue("damageComponents", out var components)) next["explosionDamageComponents"] = components;
        else
        {
            using var fallback = new GDictionary { ["shell"] = original.TryGetValue("damage", out var dmg) ? dmg : 0 };
            next["explosionDamageComponents"] = fallback;
        }
        using var source = Child(original, "fullCharge");
        if (source == null) return next;
        using var full = source.Duplicate();
        if (full.TryGetValue("damageComponents", out var damage) && !full.ContainsKey("explosionDamageComponents"))
            full["explosionDamageComponents"] = damage;
        if (full.TryGetValue("dpDamage", out var dp) && !full.ContainsKey("explosionDp")) full["explosionDp"] = dp;
        next["fullCharge"] = full;
        return next;
    }

    public bool cycle_mode(int index, GArray originals)
    {
        if ((uint)index >= (uint)_activeSources.Count || index != _state.slot && index != _state.secondary_slot)
            return false;
        using var current = Active(index);
        if (cannon_mode(current) < 0) return false;
        using var entry = originals[index];
        using var original = entry.AsGodotDictionary();
        using var radius = _scene.Call("_outer_radius", original);
        var next = cannon_variant(current, original, radius.AsDouble());
        // Switching back selects the already borrowed catalog dictionary.
        // Dispose a wrapper here only for an independently authored variant.
        using var owned = ReferenceEquals(next, original) || ReferenceEquals(next, current) ? null : next;
        _activeSources[index] = next;
        define_order(index, ordered_weapon(next), _slots[index].Ranged);
        _scene.Call("_bind_ai_profile", index);
        Notify("switchRanged");
        return true;
    }

    public void cycle_secondary(GArray choices)
    {
        if (choices.Count == 0) return;
        int at = choices.IndexOf(_state.secondary_slot);
        choose_slot(choices[(at + 1) % choices.Count].AsInt32(), true);
    }

    public bool request_artillery(int index, Vector2 target, GArray main, GArray secondary)
    {
        if ((uint)index >= (uint)_slots.Length || damage_blocked(index) ||
            !main.Contains(index) && !secondary.Contains(index)) return false;
        using var gun = Active(index);
        using var mortar = Child(gun, "mortar");
        if (mortar == null || blocked(special_stage.Count > 0 || _state.clash.Count > 0, HasJobs) ||
            !_scene.Call(Legal, mortar, target).AsBool()) return false;
        _state.order_target = target;
        return trigger(index, false, 0, 0);
    }

    public Variant guided_target(int index) =>
        (uint)index < (uint)lock_progress.Count && lock_progress[index].AsDouble() >= 1 ? lock_targets[index] : default;

    public GDictionary current_stage()
    {
        if (special_stage.Count > 0) return special_stage;
        if (combo < 0) return new();
        using var gun = Active(combo_slot);
        using var stages = Items(gun, "combos");
        if (combo < stages!.Count)
        {
            using var data = stages[combo];
            return data.AsGodotDictionary();
        }
        using var entry = Plan(combo_slot).Get(combo == stages.Count ? "charged_release" : "charge_stage");
        return entry.AsGodotDictionary();
    }

    // Both the initial pose and the fully charged strike use this same clock.
    public void charge_stages(GDictionary source, GodotObject plan)
    {
        using var spec = Child(source, "meleeCharge");
        if (spec == null) return;
        using var list = Items(source, "combos");
        using var first = list![0];
        using var initial = first.AsGodotDictionary();
        using var stage = initial.Duplicate();
        using var baseDamage = Child(initial, "damageComponents") ?? Child(source, "damageComponents");
        using var damage = baseDamage!.Duplicate();
        double ratio = Number(spec, "baseDamageMultiplier", 1);
        foreach (var pair in baseDamage) damage[pair.Key] = pair.Value.AsDouble() * ratio;
        stage["damageComponents"] = damage;
        using var payload = Child(source, "nativePayload");
        double dp = Number(stage, "dpDamage", payload == null ? 0 : Number(payload, "DpDamage", 0));
        double dpBase = Number(spec, "baseDpMultiplier", 1);
        stage["dpDamage"] = dp * dpBase;
        stage["sweepScale"] = Math.Max(.1, Number(spec, "sweepScale", 1));
        stage["boostLungeSpeedPercent"] = Number(source, "boostLungeSpeedPercent", 112.5);
        plan.Set("charge_stage", stage);

        using var full = stage.Duplicate();
        double duration = Number(stage, "animationDuration", 1.2);
        double tail = duration - Number(stage, "hitEnd", .44);
        double extra = Math.Max(0, Number(spec, "extraRecovery", 0)) / Number(source, "meleeSpeed", 1);
        full["returnRate"] = Number(stage, "returnRate", 1) * (tail / Math.Max(.001, tail + extra));
        full["animationDuration"] = duration + extra;
        full["chargedMelee"] = true;
        full["additionalMovementBaseDistance"] = Number(stage, "additionalMovementBaseDistance", 0) *
            Math.Max(0, Number(spec, "lungeMultiplier", 1));
        using var increased = damage.Duplicate();
        ratio = Number(spec, "damageMultiplier", 1);
        foreach (var pair in damage) increased[pair.Key] = pair.Value.AsDouble() * ratio;
        full["damageComponents"] = increased;
        full["dpDamage"] = dp * Number(spec, "fullDpMultiplier", dpBase);
        plan.Set("charged_release", full);
    }

    // Keep combo age and snapshots in real seconds. The source wind-up
    // remains in clip time, and charging the gauge takes the original time.
    private static void ScaleStageClock(GDictionary stage, double speed)
    {
        double hit = Number(stage, "hitStart", .24);
        stage["meleeSpeed"] = speed;
        if (!stage.ContainsKey("sourceWindup")) stage["sourceWindup"] = Number(stage, "chargeReleaseTime", hit);
        stage["playbackRate"] = Number(stage, "playbackRate", 1) * speed;
        stage["hitStart"] = hit / speed;
        stage["hitEnd"] = Number(stage, "hitEnd", .44) / speed;
        stage["animationDuration"] = Number(stage, "animationDuration", 1.2) / speed;
        if (stage.ContainsKey("spinDegrees")) stage["spinDuration"] = Number(stage, "spinDuration", .36) / speed;
        ScaleOptional("chargeReleaseTime");
        ScaleOptional("spinStart");
        ScaleOptional("additionalMovementStart");
        ScaleOptional("additionalMovementEnd");

        void ScaleOptional(string key)
        {
            if (stage.TryGetValue(key, out var value)) stage[key] = value.AsDouble() / speed;
        }
    }

    private static void ScaleSpecialStage(GDictionary parent, string key, double speed)
    {
        using var original = Child(parent, key);
        if (original == null) return;
        using var stage = original.Duplicate();
        ScaleStageClock(stage, speed);
        parent[key] = stage;
    }

    public GDictionary timed_melee_weapon(GDictionary source, GDictionary animations,
        double cooldown, double scale, double windupLimit, double passiveSpeed)
    {
        using var combos = Items(source, "combos");
        if (Flag(source, "actionWeapon"))
        {
            // Travel and reuse times are in seconds, independent of melee buffs.
            var action = source.Duplicate();
            using var setup = Child(source, "tuning");
            action["recovery"] = setup == null ? cooldown : Number(setup, "interval", cooldown);
            action["meleeSpeed"] = 1.0;
            return action;
        }
        using var head = combos![0];
        using var first = head.AsGodotDictionary();
        double tail = Math.Max(0, Number(first, "animationDuration", 1.2) - Number(first, "hitEnd", .44)) * scale;
        using var tuning = Child(source, "tuning");
        bool authored = tuning?.ContainsKey("returnTime") == true;
        if (authored) tail = Math.Max(0, Number(tuning!, "returnTime", tail));
        using var chargeSpec = Child(source, "meleeCharge");
        var adjusted = source.Duplicate();
        double speed = Number(source, "meleeSpeed", 1);
        speed = double.IsFinite(speed) ? Math.Clamp(speed, .1, 5) : 1;
        speed *= passiveSpeed;
        adjusted["meleeSpeed"] = speed;
        adjusted["recovery"] = cooldown / speed;
        using var stages = combos.Duplicate();
        for (int i = 0; i < stages.Count; ++i)
        {
            using var item = combos[i];
            using var original = item.AsGodotDictionary();
            using var stage = original.Duplicate();
            double start = Number(stage, "hitStart", .24), end = Number(stage, "hitEnd", .44);
            if (chargeSpec != null) stage["chargeReleaseTime"] = Math.Min(start, Math.Max(0, Number(chargeSpec, "raiseSeconds", start * .85)));
            double remaining = Math.Max(0, Number(stage, "animationDuration", 1.2) - end);
            string clip = Text(stage, "clip", Text(source, "clip"));
            int cut = clip.IndexOf("__Armory_", StringComparison.Ordinal);
            if (cut >= 0) clip = clip[..cut];
            // B / DB are per-strike clips: the following F in a BF combo
            // still moves at its own speed. Keep the boost bonus independent.
            bool cappedWindup = clip is "Common_Melee_B" or "Common_Melee_B_L" or "Common_Melee_Double_B";
            if (cappedWindup || clip is "Common_Melee_B2" or "Common_Melee_B3")
                stage["additionalMovementBaseDistance"] = Number(stage, "additionalMovementBaseDistance", 0) * 1.25;
            if (cappedWindup)
            {
                double advance = Math.Max(0, start - windupLimit);
                if (!stage.ContainsKey("sourceWindup")) stage["sourceWindup"] = start;
                stage["hitStart"] = start - advance;
                end -= advance;
                stage["hitEnd"] = end;
            }
            if (authored)
            {
                using var animation = Child(animations, Text(stage, "clip", clip));
                double rate = Number(stage, "playbackRate", 1), hit = Number(stage, "hitStart", start);
                double windup = Number(stage, "sourceWindup", hit);
                double length = animation == null ? 0 : Number(animation, "duration", 0);
                if (rate > 0 && length > windup)
                    remaining = Math.Max(0, (length - windup) / rate - (end - Number(stage, "chargeReleaseTime", hit)));
            }
            stage["animationDuration"] = end + tail;
            stage["returnRate"] = tail > 0 ? remaining / tail : 1.0;
            if (speed != 1) ScaleStageClock(stage, speed);
            stages[i] = stage;
        }
        adjusted["combos"] = stages;
        if (speed != 1)
        {
            ScaleSpecialStage(adjusted, "clashFinish", speed);
            using var originalCounter = Child(source, "counter");
            if (originalCounter != null)
            {
                using var counter = originalCounter.Duplicate();
                ScaleSpecialStage(counter, "stage", speed);
                adjusted["counter"] = counter;
            }
        }
        return adjusted;
    }
}
