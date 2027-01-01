using Godot;
using System;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// Native dictionary keys are allocated once at the scene boundary. Constructing
// a Variant from a string at every AI lookup also allocates a finalizer object.
internal static class BattleKey
{
    internal static readonly Variant Aim = "aim";
    internal static readonly Variant AimActor = "aim_actor";
    internal static readonly Variant ArtillerySlot = "artillery_slot";
    internal static readonly Variant BoardTarget = "board_target";
    internal static readonly Variant Body = "body";
    internal static readonly Variant Boost = "boost";
    internal static readonly Variant Braking = "braking";
    internal static readonly Variant Breach = "breach";
    internal static readonly Variant BuildPoint = "build_point";
    internal static readonly Variant Clear = "clear";
    internal static readonly Variant Collider = "collider";
    internal static readonly Variant CycleSecondary = "cycle_secondary";
    internal static readonly Variant DefendUntil = "defend_until";
    internal static readonly Variant Destination = "destination";
    internal static readonly Variant Distance = "distance";
    internal static readonly Variant Entries = "entries";
    internal static readonly Variant Expires = "expires";
    internal static readonly Variant Fire = "fire";
    internal static readonly Variant FireAfter = "fire_after";
    internal static readonly Variant FlankDetour = "flankDetour";
    internal static readonly Variant Flight = "flight";
    internal static readonly Variant Guard = "guard";
    internal static readonly Variant Hp = "hp";
    internal static readonly Variant Hq = "hq";
    internal static readonly Variant Id = "id";
    internal static readonly Variant Interact = "interact";
    internal static readonly Variant Kind = "kind";
    internal static readonly Variant LastExposure = "last_exposure";
    internal static readonly Variant MainSlots = "main_slots";
    internal static readonly Variant Move = "move";
    internal static readonly Variant NavGoal = "nav_goal";
    internal static readonly Variant NavPosition = "nav_position";
    internal static readonly Variant NavSample = "nav_sample";
    internal static readonly Variant NavTime = "nav_time";
    internal static readonly Variant NextDecision = "next_decision";
    internal static readonly Variant NextSafetyCheck = "next_safety_check";
    internal static readonly Variant NextTackle = "next_tackle";
    internal static readonly Variant Order = "order";
    internal static readonly Variant OrderSerial = "order_serial";
    internal static readonly Variant Ordered = "ordered";
    internal static readonly Variant Owner = "owner";
    internal static readonly Variant ParentHq = "parent_hq";
    internal static readonly Variant PatrolLeg = "patrol_leg";
    internal static readonly Variant Perceived = "perceived";
    internal static readonly Variant Personality = "personality";
    internal static readonly Variant Pilot = "pilot";
    internal static readonly Variant Point = "point";
    internal static readonly Variant Position = "position";
    internal static readonly Variant Priority = "priority";
    internal static readonly Variant Radius = "radius";
    internal static readonly Variant Reload = "reload";
    internal static readonly Variant ReloadSecondary = "reload_secondary";
    internal static readonly Variant Rethink = "rethink";
    internal static readonly Variant Retreat = "retreat";
    internal static readonly Variant RetryReturn = "retry_return";
    internal static readonly Variant ReturnDestination = "return_destination";
    internal static readonly Variant Scoped = "scoped";
    internal static readonly Variant Secondary = "secondary";
    internal static readonly Variant SecondarySlot = "secondary_slot";
    internal static readonly Variant SecondarySlots = "secondary_slots";
    internal static readonly Variant Serial = "serial";
    internal static readonly Variant Slot = "slot";
    internal static readonly Variant StationId = "station_id";
    internal static readonly Variant Structure = "structure";
    internal static readonly Variant StructureId = "structure_id";
    internal static readonly Variant StructureScan = "structure_scan";
    internal static readonly Variant System = "system";
    internal static readonly Variant Tackle = "tackle";
    internal static readonly Variant Target = "target";
    internal static readonly Variant Transform = "transform";
    internal static readonly Variant Waypoints = "waypoints";
    internal static readonly Variant WeaponUntil = "weapon_until";
    internal static readonly Variant X = "x";
    internal static readonly Variant Y = "y";
}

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

    // The steering vector carries boost, emergency shield and flight in Z.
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
