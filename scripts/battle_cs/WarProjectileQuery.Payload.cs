using System;
using Godot;
using GDictionary = Godot.Collections.Dictionary;
using GArray = Godot.Collections.Array;

namespace ProjectWar.Battle;

public partial class WarProjectileQuery
{
    // All the paths (direct splash, strategic devices and diffusion) apply
    // the same falloff. Editing a weapon never mutates a prior launch.
    private static GDictionary? Part(GDictionary? source, string key) =>
        source != null && source.TryGetValue(key, out var value) && value.VariantType == Variant.Type.Dictionary
            ? value.AsGodotDictionary() : null;

    private static double Value(GDictionary? source, string key, double fallback = 0) =>
        source != null && source.TryGetValue(key, out var value) ? value.AsDouble() : fallback;

    private static void ScaleComponents(GDictionary? components, double factor)
    {
        if (components == null) return;
        foreach (var row in components) components[row.Key] = row.Value.AsDouble() * factor;
    }

    private static void ScaleIfPresent(GDictionary data, string key, double factor)
    {
        if (data.TryGetValue(key, out var value)) data[key] = value.AsDouble() * factor;
    }

    public GDictionary attenuate(GDictionary weapon, int ordinal)
    {
        if (ordinal <= 0) return weapon;
        double factor = Math.Pow(Math.Clamp(Value(weapon, "penetrationFalloff", 1), 0, 1), ordinal);
        var result = weapon.Duplicate(true);
        using var direct = Part(result, "damageComponents");
        using var area = Part(result, "explosionDamageComponents");
        ScaleComponents(direct, factor);
        ScaleComponents(area, factor);
        ScaleIfPresent(result, "damage", factor);
        ScaleIfPresent(result, "damagePerShot", factor);
        ScaleIfPresent(result, "explosionDamage", factor);
        ScaleIfPresent(result, "explosionDp", factor);
        using var profiles = Part(result, "damageProfile");
        if (profiles != null)
            foreach (var entry in profiles)
            {
                using var profile = entry.Value.AsGodotDictionary();
                ScaleIfPresent(profile, "dp", factor);
                using var components = Part(profile, "components");
                ScaleComponents(components, factor);
            }
        using var native = Part(result, "nativePayload");
        if (native != null) native["DpDamage"] = Value(native, "DpDamage") * factor;
        return result;
    }

    public double falloff(GDictionary weapon, double distance, double inner, double outer)
    {
        if (weapon.TryGetValue("explosionEdgeMultiplier", out var edge))
            return Mathf.Lerp(1.0, Math.Clamp(edge.AsDouble(), 0, 1),
                Math.Clamp((distance - inner) / Math.Max(0.001, outer - inner), 0, 1));
        if (distance <= inner) return 1;
        using var native = Part(weapon, "nativePayload");
        return Value(native, "ProjectileBlastDamageModifier", 0.2);
    }

    public GDictionary scaled_splash(GDictionary weapon, double factor, double dp)
    {
        var result = weapon.Duplicate();
        using var parts = Part(weapon, "damageComponents");
        var scaled = new GDictionary();
        if (parts != null)
            foreach (var component in parts) scaled[component.Key] = component.Value.AsDouble() * factor;
        result["damageComponents"] = scaled;
        result["damageProfile"] = new GDictionary { ["direct"] = new GDictionary { ["dp"] = dp * factor } };
        return result;
    }

    // Short emitters specify total discharge damage. Round cumulative
    // differences so the last pulse also receives any fractional remainder.
    private static double Portion(double total, int ticks, int index) =>
        Math.Round(total / ticks * (index + 1), MidpointRounding.AwayFromZero) -
        Math.Round(total / ticks * index, MidpointRounding.AwayFromZero);

    public GDictionary short_payload(GDictionary weapon, int ticks, double born, double spacing)
    {
        int index = Math.Clamp((int)Math.Round(born / (2 * spacing), MidpointRounding.AwayFromZero), 0, ticks - 1);
        var result = weapon.Duplicate();
        using var source = Part(weapon, "damageComponents");
        var components = source?.Duplicate() ?? new GDictionary { ["beam"] = Value(weapon, "damage") };
        double total = 0;
        foreach (var part in components)
        {
            double amount = Portion(part.Value.AsDouble(), ticks, index);
            total += amount;
            components[part.Key] = amount;
        }
        result["damageComponents"] = components;
        result["damage"] = result["damagePerShot"] = total;
        using var profile = Part(weapon, "damageProfile");
        var copy = profile?.Duplicate() ?? new GDictionary();
        using var previous = Part(profile, "direct");
        var direct = previous?.Duplicate() ?? new GDictionary();
        direct["components"] = components;
        using var native = Part(weapon, "nativePayload");
        direct["dp"] = Portion(Value(previous, "dp", Value(native, "DpDamage")), ticks, index);
        copy["direct"] = direct;
        result["damageProfile"] = copy;
        return result;
    }

    // Shot metadata is decoded only at setup. Carrier and field guns share
    // authoring units, while keeping the original editor-visible damage keys.
    public GDictionary emplacement(string family, GDictionary art, int damage, int dp,
        double interval, double distance, double speed)
    {
        bool beam = family == "BM";
        string type = beam ? "beam" : "shell";
        var components = new GDictionary { [type] = damage };
        var native = new GDictionary { ["DpDamage"] = dp, [beam ? "BeamDamage" : "ShellDamage"] = damage };
        var projectile = new GDictionary
        {
            ["texture"] = "res://assets/projectiles/" + art["art"].AsString() + ".png",
            ["scale"] = art["scale"], ["forwardOffset"] = art["offset"],
            ["spreadAngle"] = art["spread"], ["spreadDegrees"] = art["spread"]
        };
        if (family == "MS")
        {
            projectile["homingTurnRate"] = 125 * (Math.PI / 180);
            projectile["trackingSeconds"] = 1.5;
        }
        var direct = new GDictionary { ["components"] = components, ["dp"] = dp };
        var profile = new GDictionary { ["direct"] = direct };
        var result = new GDictionary
        {
            ["id"] = "Tower_" + family, ["category"] = art["category"], ["type"] = type,
            ["tuning"] = new GDictionary { ["interval"] = interval, ["range"] = distance,
                ["speed"] = speed, ["lifetime"] = distance / speed },
            ["damage"] = damage, ["damagePerShot"] = damage, ["damageComponents"] = components,
            ["nativePayload"] = native, ["damageProfile"] = profile, ["projectile"] = projectile,
            ["muzzleEffects"] = new GArray { art["flash"] }, ["hitEffect"] = art["hit"],
            ["sound"] = new GDictionary { ["file"] = "res://assets/sounds/" + art["sound"].AsString() + ".ogg",
                ["volume"] = art["volume"] }
        };
        if (family is "CN" or "MS")
        {
            double radius = family == "CN" ? 130 : 91;
            result["explosionRadius"] = radius;
            result["explosionInnerRadius"] = radius * 0.5;
            result["explosionDamage"] = damage;
            result["explosionDp"] = dp;
            result["explosionDamageComponents"] = components;
            profile["area"] = direct;
        }
        return result;
    }

    // Invalidation scope is decided before applying damage. An ordinary
    // projectile expiring in clear space cannot alter a previously traced ray.
    public int impact_scope(bool volley, bool straight, double radius, bool module,
        bool hit, bool isolated, bool expired)
    {
        ++_authorRevision;
        bool direct = volley && straight && radius <= 0 && !module;
        if (direct && hit && isolated) return 1;
        if (direct && expired && !hit) return 0;
        invalidate_volley();
        return 2;
    }

    public bool remote_owner(bool localEffect, bool connectedHost, int owner, int player, bool confirmed) =>
        !localEffect && connectedHost && owner > 0 && owner != player && !confirmed;

    public double blast_inner(GDictionary weapon, double inner, double outer) =>
        Math.Min(weapon.ContainsKey("explosionEdgeMultiplier") ? Value(weapon, "explosionInnerRadius") : inner, outer);

    public GDictionary splash_payload(GDictionary weapon)
    {
        var result = weapon.Duplicate();
        result["areaDamage"] = true;
        if (weapon.TryGetValue("explosionDamageComponents", out var parts))
            result["damageComponents"] = parts;
        else
        {
            using var profile = Part(weapon, "damageProfile");
            using var area = Part(profile, "area");
            if (area != null && area.TryGetValue("components", out parts)) result["damageComponents"] = parts;
            else if (!weapon.ContainsKey("damageComponents")) result["damageComponents"] = new GDictionary();
        }
        return result;
    }
}
