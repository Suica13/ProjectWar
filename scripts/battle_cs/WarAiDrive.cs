using Godot;
using System;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// Decisions share the existing AI memory. Orders, forced retreats, station
// arrivals and handovers can clear that same state before the next decision.
public partial class WarAiDrive : RefCounted
{
    private static readonly Variant Boost = "boost", Hold = "boost_hold_until",
        Restart = "boost_restart_at", Direction = "boost_direction", SteerTime = "steer_time",
        AvoidUntil = "avoid_until", AvoidDirection = "avoid_direction", Braking = "braking";

    private static double Time(GDictionary memory, Variant key, double fallback = 0) =>
        memory.TryGetValue(key, out var value) ? value.AsDouble() : fallback;

    // The selection and the firing policy run serially before the actor's
    // command is submitted. Return one packed copy for those two consumers.
    // Storage is indexed by loadout size, not unit or slot id. No unit,
    // weapon or ammunition state is retained between decisions.
    private readonly System.Collections.Generic.Dictionary<int, byte[]> _stockBuffers = new();
    public byte[] read_stock(WarUnitState unit, int count)
    {
        if (!_stockBuffers.TryGetValue(count, out var stock))
            _stockBuffers.Add(count, stock = new byte[count]);
        var weapons = unit.Weapons;
        for (int i = 0; i < count; i++)
            stock[i] = (byte)((weapons.has_round(i) ? 1 : 0) | (weapons.in_stock(i) ? 2 : 0));
        return stock;
    }

    public bool retreat(WarUnitState unit, int personality, bool previous, bool outOfAmmo)
    {
        if (outOfAmmo) return true;
        double threshold = personality == 0 ? 0.18 : personality == 1 ? 0.30 : 0.42;
        if (unit.hp >= unit.maximum_hp * (personality == 2 ? 0.85 : 0.95)) return false;
        return previous || unit.hp < unit.maximum_hp * threshold;
    }

    public bool update_boost(GDictionary memory, double now, bool requested, bool stop, bool ready)
    {
        bool active = memory.TryGetValue(Boost, out var value) && value.AsBool();
        if (active && (stop || (!requested && now >= Time(memory, Hold))))
        {
            active = false;
            memory[Restart] = now + 0.6;
        }
        else if (!active && requested && !stop && ready && now >= Time(memory, Restart))
        {
            active = true;
            memory[Hold] = now + 0.45;
        }
        memory[Boost] = active;
        return active;
    }

    // Keep the same sidestep until the hold expires. The magnitude remains
    // live, including the last instant a projectile leaves the threat field.
    private static Vector2 Avoid(GDictionary memory, double now, Vector2 danger)
    {
        if (danger.LengthSquared() <= 0.01) return danger;
        Vector2 direction;
        if (now >= Time(memory, AvoidUntil))
        {
            direction = danger.Normalized();
            memory[AvoidDirection] = direction;
            memory[AvoidUntil] = now + 0.7;
        }
        else direction = memory.TryGetValue(AvoidDirection, out var side) ? side.AsVector2() : danger;
        return direction * danger.Length();
    }

    public Vector3 neighbors(WarUnitState unit, WarBattleGrid grid, Vector2 move,
        bool staging, double forwardSpeed, double spacing)
    {
        bool predict = staging && !move.IsZeroApprox();
        grid.SteeringSample(unit, predict, out var origin, out var velocity);
        return Neighbors(unit, grid, move, staging, predict, origin, velocity, forwardSpeed, spacing);
    }

    private static Vector3 Neighbors(WarUnitState unit, WarBattleGrid grid, Vector2 move,
        bool staging, bool predict, Vector2 origin, Vector2 velocity, double forwardSpeed, double spacing)
    {
        Vector2 travel = default;
        if (predict)
        {
            var intended = move * Math.Max(velocity.Length(), (float)forwardSpeed);
            travel = intended.Lerp(velocity, 0.4f);
        }
        return grid.avoid_neighbors(unit.actor_id, unit.team, origin, move, travel, staging, predict, spacing);
    }

    // Input bits match BattleAI.Drive. Output XY is the full analog steering
    // vector, Z packs boost, emergency shield and flight for the same command.
    [Flags]
    private enum Drive
    {
        Retreat = 1, Capture = 2, Repair = 4, Vehicle = 8, Scoped = 16,
        Artillery = 32, Chase = 64, Target = 128
    }

    public Vector3 steer(WarUnitState unit, GDictionary memory, WarBattleGrid grid,
        WarThreatField? threats, Vector2 move, double now, int personality, int flags,
        double distance, double fuel, double forwardSpeed, double spacing)
    {
        Drive drive = (Drive)flags;
        bool retreating = (drive & Drive.Retreat) != 0;
        bool repairing = (drive & Drive.Repair) != 0;
        bool staging = (drive & (Drive.Retreat | Drive.Capture)) != 0;
        bool guard = false;
        grid.SteeringSample(unit, threats != null || staging && !repairing, out var origin, out var velocity);
        Vector2 danger = threats == null ? Vector2.Zero :
            Avoid(memory, now, threats.avoid(origin, velocity, unit.team, false));
        if (!retreating && danger.LengthSquared() > 0.01)
        {
            move = (move + danger * (personality == 0 ? 1.2f : personality == 1 ? 2f : 1.7f)).LimitLength();
            guard = unit.shield_hp > 0 && move.LengthSquared() < 0.1;
        }
        bool brake = repairing;
        if (!repairing)
        {
            var steer = Neighbors(unit, grid, move, staging, staging && !move.IsZeroApprox(),
                origin, velocity, forwardSpeed, spacing);
            move = new Vector2(steer.X, steer.Y);
            brake = steer.Z != 0;
        }
        if ((drive & Drive.Vehicle) != 0 && !move.IsZeroApprox())
        {
            Vector2 direction = move.Normalized();
            double dot = Vector2.FromAngle((float)unit.facing).Dot(direction);
            if (dot < 0.85)
            {
                move = direction * (float)Math.Max(0.04, move.Length() * Math.Max(0, dot) * 0.5);
                brake = true;
            }
        }
        if (brake) memory[Braking] = true;
        else brake = memory.TryGetValue(Braking, out var slowing) && slowing.AsBool();

        // A reversal drops the pulse, allowing immediate counter-thrust. Do
        // not persist this extra brake in navigation's arrival state.
        bool hadDirection = memory.TryGetValue(Direction, out var d);
        var previous = hadDirection ? d.AsVector2() : default;
        if (!brake && !previous.IsZeroApprox())
            brake = previous.Normalized().Dot(move.Normalized()) < 0.5f;
        bool moving = move.LengthSquared() > 0.04;
        bool request = !brake && (drive & (Drive.Scoped | Drive.Artillery)) == 0 &&
            !repairing && moving && (retreating || distance > 700 || (drive & Drive.Chase) != 0 ||
            danger.LengthSquared() > 0.1);
        var weapons = unit.Weapons;
        // Test the live managed columns before touching any Godot dictionary.
        bool stop = brake || !moving || repairing || unit.stun_remaining > 0 ||
            unit.entry_remaining > 0 || unit.evasion > 0 || unit.boost_exhausted ||
            unit.boost_heat >= fuel * 0.85 ||
            weapons.blocked(weapons.special_stage.Count != 0 || unit.clash.Count != 0, weapons.HasJobs);
        bool boosting = update_boost(memory, now, request, stop, unit.boost_heat <= fuel * 0.3);
        if (boosting)
        {
            if (previous.LengthSquared() > 0.01 && move.LengthSquared() > 0.01)
            {
                double limit = Math.PI * Math.Clamp(now - Time(memory, SteerTime, now), 0, 0.2);
                float angle = (float)Math.Clamp(previous.AngleTo(move), -limit, limit);
                move = previous.Normalized().Rotated(angle) * move.Length();
            }
            memory[Direction] = move;
        }
        else if (hadDirection) memory.Remove(Direction);
        memory[SteerTime] = now;
        if (weapons.Channeling || (drive & Drive.Artillery) != 0)
        {
            move = default;
            boosting = false;
        }
        bool flight = !repairing && (drive & Drive.Target) != 0 && !unit.in_space && !unit.flying &&
            !unit.boost_exhausted && unit.boost_heat < fuel * 0.35 && unit.form_cooldown == 0;
        return new Vector3(move.X, move.Y, (boosting ? 1 : 0) | (guard ? 2 : 0) | (flight ? 4 : 0));
    }
}
