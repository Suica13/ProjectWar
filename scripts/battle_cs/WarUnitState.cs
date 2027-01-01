using System;
using Godot;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

/// <summary>
/// Combat transitions use the live actor values at tick entry. A network
/// correction, respawn or form change may replace them between any two ticks.
/// No shadow copy of health, DP, timers, or authority is retained here.
/// </summary>
public partial class WarUnitState : RefCounted
{
    public double path_refresh { get => _data.path_refresh[_row]; set => _data.path_refresh[_row] = value; }
    // Godot copies double[] into a PackedFloat64Array at the binding boundary.
    // Reuse the managed staging buffer by length. The actor's live state is
    // never read from this storage, and earlier script results stay independent.
    private readonly double[]?[] _scratch = new double[9][];
    private double[] Reply(ReadOnlySpan<double> values)
    {
        var row = _scratch[values.Length] ??= new double[values.Length];
        values.CopyTo(row);
        return row;
    }

    private static double Decay(double time, double delta) => Math.Max(0.0, time - delta);

    // Preserve event order. A daze may be followed by a longer status stun
    // in the very same attack. Only a knockdown grants recovery protection.
    public double[] impact(double dp, double stun, bool down, double protection,
        double damage, double critical, bool guarding, bool assaultArmor, bool comboControl,
        double percent, double flat, double parts, bool tackling, bool evading,
        double maximum, double dazeThreshold, double staggerDuration, double dazeDuration,
        double statusStun)
    {
        damage *= critical * (guarding ? 0.75 : 1.0);
        if (down || protection > 0) damage = 0;
        if (assaultArmor) damage *= 0.75;
        if (comboControl) damage *= 0.75;
        dp += Math.Max(0, damage * (1 - percent * parts / 100) - flat * parts)
              * (tackling ? 0.5 : 1.0) * (evading ? 0.5 : 1.0);
        int eventId = 0;
        if (dp >= maximum && !down && protection <= 0)
        {
            dp = maximum;
            down = true;
            stun = staggerDuration;
            eventId = 1;
        }
        else if (dp >= maximum * dazeThreshold && stun <= 0)
        {
            stun = dazeDuration;
            eventId = 2;
        }
        double extra = statusStun > stun && protection <= 0 && !down ? statusStun : 0;
        return Reply([dp, stun, down ? 1 : 0, eventId, extra]);
    }

    private static double Number(GDictionary source, Variant key) =>
        source.TryGetValue(key, out var v) ? v.AsDouble() : 0.0;

    public double[] resolve_hit(GDictionary components, GDictionary bonuses, GDictionary defenses,
        double baseBonus, double parts, double critical, bool guarding, bool evading,
        bool tackleMelee, double trueDamage, double shieldHp)
    {
        double total = 0, beam = 0;
        foreach (var component in components)
        {
            string kind = component.Key.AsString();
            string group = kind switch { "meleeBeam" => "beam", "meleeShell" => "shell", _ => kind };
            double bonus = kind switch
            {
                "beam" or "beamAP" or "meleeBeam" => Number(bonuses, "beam"),
                "shell" or "shellAP" or "meleeShell" => Number(bonuses, "shell"),
                _ => 0
            };
            double value = component.Value.AsDouble() * (1 + (baseBonus + bonus) * parts / 100);
            if (defenses.TryGetValue(group, out var row))
            {
                using var defense = row.AsGodotDictionary();
                value = value * (1 - Number(defense, "percent") / 100) - Number(defense, "flat");
            }
            value = Math.Max(0, value);
            total += value;
            // Only direct beam components are absorbed by the I-field.
            if (kind == "beam") beam += value;
        }
        double amount = double.IsNaN(trueDamage)
            ? Math.Round(total * critical * (guarding ? 0.75 : 1.0), MidpointRounding.AwayFromZero)
            : trueDamage;
        if (evading) amount *= 0.5;
        if (tackleMelee) amount *= 0.5;
        // Shield overflow bypasses DP. Contact effects and break events run
        // in the scene after both the shield and the hull have been updated.
        return Reply([amount, beam > 0 ? beam / total : 0.0,
            Math.Max(0, shieldHp - amount), Math.Max(0, amount - shieldHp)]);
    }

    // A roll is allowed with less than one action's worth of heat left.
    // A stale replicated animation alone cannot bypass the local input guard.
    public double evasion_heat(double hp, double entryTime, double now, double until,
        double remaining, bool exhausted, bool equipped, bool locked,
        double heat, double capacity, double cost)
    {
        if (hp <= 0 || entryTime > 0 || now < until || remaining > 0 || exhausted ||
            !equipped || locked || capacity <= 0) return -1;
        return Math.Min(capacity, heat + cost);
    }

    public double detonation_time(double time, double delta) => Decay(time, delta);

    public double system_heal(double hp, double maxHp, double fraction, bool purge)
    {
        if (purge) fraction = Math.Clamp(fraction, 0, 1);
        else if (fraction <= 0) return hp;
        return Math.Min(maxHp, hp + maxHp * fraction);
    }

    // Active systems advance even during a melee clash. The actor may change
    // form when the effect expires, so input is evaluated only after commit.
    public double[] tick_system(double delta, double age, double left, double hp,
        double maxHp, double drain, double stopFraction, bool overboost, bool overdrive,
        bool lostCamera, bool authority)
    {
        left = Decay(left, delta);
        if (authority && drain > 0)
            hp = Math.Max(overboost ? 0 : maxHp * stopFraction, hp - maxHp * drain * delta);
        bool expired = left <= 0 || (overdrive && hp <= maxHp * 0.1) || lostCamera;
        return Reply([age + delta, left, hp, expired ? 1 : 0]);
    }

    // Ejection alone may interrupt full boost or start during cooldown.
    public bool system_available(bool ejection, bool active, bool fullBoost,
        double cooldown, double hp, double minimum, double stun, double entryTime,
        bool locked, bool melee, bool burst)
    {
        bool ready = ejection ? !active || fullBoost : !active && cooldown <= 0;
        return ready && hp > minimum && stun <= 0 && entryTime <= 0 && !locked && !melee && !burst;
    }

    public double[] system_input(double delta, double charge, double seconds, bool changed)
    {
        double value = Math.Min(1.0, (changed ? 0 : charge) + delta / Math.Max(0.01, seconds));
        return Reply([value, value >= 1 - 0.000001 ? 1 : 0]);
    }

    public double[] cooldowns(double delta, double system, double form, double evade)
        => Reply([Decay(system, delta), Decay(form, delta), Decay(evade, delta)]);
}
