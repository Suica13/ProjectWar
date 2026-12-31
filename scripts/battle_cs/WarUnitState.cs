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

    // Return the exact elapsed burn slice, including a short final tick. Only
    // authority accumulates damage. Clients still advance the duration locally.
    public double[] recover(double delta, double stun, double protection, bool down,
        double delay, double dp, double burn, double accumulator, bool authority,
        double recovery, double grace)
    {
        bool stoodUp = stun > 0 && stun <= delta;
        protection = stoodUp && down ? grace : Decay(protection, delta);
        stun = Decay(stun, delta);
        delay = Decay(delay, delta);
        if (stoodUp)
        {
            dp = delay = 0;
            down = false;
        }
        else if (delay == 0 && stun <= 0)
            dp = Math.Max(0, dp - recovery * delta);
        double slice = Math.Min(burn, delta);
        burn = Decay(burn, delta);
        double damage = 0;
        if (slice > 0 && authority)
        {
            accumulator += slice;
            if (accumulator >= 0.25 || burn == 0)
            {
                damage = 200 * accumulator;
                accumulator = 0;
            }
        }
        return Reply([stun, protection, down ? 1 : 0, delay, dp, burn, accumulator, damage]);
    }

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
        bool tackleMelee, double trueDamage)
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
        return Reply([amount, beam > 0 ? beam / total : 0.0]);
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

    // Scene code keeps the order of entry feedback, ship loss and final
    // explosion effects. Death advances a separate timer even while exploded.
    public double[] wreck(double delta, double age, double respawn, double delay)
    {
        age += delta;
        return Reply([age, Decay(respawn, delta), age >= delay ? 1 : 0]);
    }

    public double[] entry(double delta, double time, double settle)
    {
        double next = Decay(time, delta);
        return Reply([next, time > settle && next <= settle ? 1 : 0]);
    }

    public double[] cooldowns(double delta, double system, double form, double evade)
        => Reply([Decay(system, delta), Decay(form, delta), Decay(evade, delta)]);

    public double[] tackle(double delta, double cooldown, double duration)
        => Reply([Decay(cooldown, delta), Decay(duration, delta)]);
}
