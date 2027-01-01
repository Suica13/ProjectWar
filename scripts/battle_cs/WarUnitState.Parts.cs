using Godot;
using System.Collections.Generic;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;
using Part = ProjectWar.Battle.PartRules.Part;

namespace ProjectWar.Battle;

public partial class WarUnitState
{
    private readonly Dictionary<string, Part> _partLayers = new();
    private readonly Dictionary<string, Part> _partMounts = new();
    private static GArray BuildLocations()
    {
        GArray result = new();
        for (int i = 0; i < (int)Part.Other; ++i) result.Add(PartRules.Name((Part)i));
        return result;
    }

    private static GDictionary? PartData(GDictionary source, string key) =>
        source.TryGetValue(key, out var child) && child.VariantType == Variant.Type.Dictionary
            ? child.AsGodotDictionary() : null;
    private static GArray? PartList(GDictionary source, string key) =>
        source.TryGetValue(key, out var child) && child.VariantType == Variant.Type.Array
            ? child.AsGodotArray() : null;

    private void BindMount(GDictionary mount, Part part)
    {
        string layer = Label(mount, "layer");
        if (layer is not ("" or "Body" or "Crotch" or "Head")) _partMounts[layer] = part;
    }

    // These dictionaries are scene projections for debris and rig visibility.
    // Equipment binding also gives paired launchers a typed lookup by layer.
    public string bind_parts(GArray weapons, GArray render, GDictionary layers, GDictionary supported, bool backpack)
    {
        layers.Clear();
        supported.Clear();
        _partLayers.Clear();
        _partMounts.Clear();
        string shield = "";
        foreach (var item in weapons)
        {
            using var weapon = item.AsGodotDictionary();
            using var parts = PartList(weapon, "requiredParts");
            if (parts == null) continue;
            if (parts.Contains("backpack")) supported["backpack"] = true;
            if (parts.Count != 1) continue;
            var part = PartRules.Parse(parts[0].AsString());
            using var muzzle = PartData(weapon, "muzzle");
            if (muzzle == null) continue;
            using var mounts = PartList(muzzle, "mounts");
            if (mounts == null) BindMount(muzzle, part);
            else foreach (var entry in mounts)
            {
                using var mount = entry.AsGodotDictionary();
                BindMount(mount, part);
            }
        }
        foreach (var item in render)
        {
            using var layer = item.AsGodotDictionary();
            using var parts = PartList(layer, "requiredParts");
            string name = Label(layer, "name");
            Part part;
            if (parts is { Count: > 0 }) part = PartRules.Parse(parts[0].AsString());
            else
            {
                part = PartRules.Layer(name, Label(layer, "bone"));
                if (part == Part.Other) part = _partMounts.GetValueOrDefault(name, Part.Other);
            }
            if (part == Part.Other) continue;
            string id = PartRules.Name(part);
            _partLayers[name] = part;
            layers[name] = id;
            supported[id] = true;
            using var when = PartData(layer, "visibleWhen");
            if (layer.ContainsKey("shieldHitbox") || when != null && Enabled(when, "shieldVisible"))
                shield = name;
        }
        if (backpack) supported["backpack"] = true;
        return shield;
    }

    internal string LayerPart(string layer) =>
        _partLayers.TryGetValue(layer, out Part part) ? PartRules.Name(part) : "";

    internal string mount_part(GDictionary mount, GArray alternatives)
    {
        string layer = Label(mount, "layer");
        var part = _partLayers.TryGetValue(layer, out Part match) ? match : PartRules.Bone(Label(mount, "bone"));
        string id = PartRules.Name(part);
        if (alternatives.Contains(id)) return id;
        using var offset = PartData(mount, "offset");
        double x = offset == null ? 0 : Setting(offset, "x");
        if (x == 0) return "";
        string side = x > 0 ? "right" : "left";
        foreach (var item in alternatives)
            if (item.AsString().StartsWith(side, System.StringComparison.Ordinal)) return item.AsString();
        return "";
    }

    internal static PartRules.Losses PartLoss(GDictionary broken) => new(
        (broken.ContainsKey("leftLeg") ? 1 : 0) + (broken.ContainsKey("rightLeg") ? 1 : 0),
        (broken.ContainsKey("leftArm") ? 1 : 0) + (broken.ContainsKey("rightArm") ? 1 : 0),
        broken.ContainsKey("backpack"));

    public double part_attack => PartLoss(part_damage).Attack;
    public double part_dp => PartLoss(part_damage).Dp;
    public bool part_ejects(long mask, string part) => PartRules.Ejects(mask, part);

    // Randomness stays in the ordered hit callback: no worker or preview can
    // advance the global generator before the authority confirms damage.
    public string struck_part(GDictionary weapon, GDictionary unit, double damage, double before)
    {
        if (damage <= 0 || before <= 0) return "";
        double modifier;
        using var melee = PartData(weapon, "melee_stage");
        if (melee != null && melee.ContainsKey("partBreakMultiplierPercent"))
            modifier = Setting(melee, "partBreakMultiplierPercent") * 0.01;
        else if (weapon.ContainsKey("partBreakModifier"))
            modifier = Setting(weapon, "partBreakModifier");
        else
        {
            using var payload = PartData(weapon, "nativePayload");
            modifier = payload == null ? 1 : Setting(payload, "PartBreakModifier", 1);
        }
        modifier *= Setting(weapon, "hitPartBreakMultiplier", 1);
        using var duel = PartData(unit, "duel");
        double strength;
        if (duel != null && duel.ContainsKey("structuralStrength"))
            strength = Setting(duel, "structuralStrength");
        else
        {
            using var source = PartData(unit, "sourceStats");
            strength = source == null ? 100 : Setting(source, "partStructuralStrength", 100);
        }
        var stress = PartRules.Stress.Apply(damage, modifier, before, strength);
        if (!stress.Exceeds(1.1) || !stress.Exceeds(GD.RandRange(0.9, 1.1))) return "";
        // Preserve the engine's PickRandom sequence without a native array
        // rooted in the assembly for the lifetime of every scene.
        using var locations = BuildLocations();
        using var choice = locations.PickRandom();
        return choice.AsString();
    }

    public bool can_break_part(GDictionary unit, string part, bool supported, bool killingHit)
    {
        using var duel = PartData(unit, "duel");
        using var rules = duel == null ? null : PartData(duel, "breakableParts");
        bool allowed = rules == null || !rules.ContainsKey(part) || Enabled(rules, part);
        return PartRules.Breakable(supported, part_damage.ContainsKey(part), hp <= 0, killingHit, exploded, allowed);
    }

    public bool detach_part(string part, string shield)
    {
        part_damage[part] = true;
        if (part != shield || shield_hp <= 0) return false;
        shield_hp = 0;
        return true;
    }
}
