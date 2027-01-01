using Godot;
using System;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarMotorKernel
{
    // Rebuild when equipment, forms or broken parts change. No engine
    // handles may enter the worker snapshot, including the special actors.
    private DriveTable _driveTable = null!;

    internal sealed class DriveTable(WarMotorKernel source)
    {
        internal readonly float[] Speeds = (float[])source._speeds.Clone();
        internal readonly float[] Turns = (float[])source._turns.Clone();
        internal readonly bool Vehicle = source._vehicle, Allowed = source._allowed, LaunchFromRest = source._launchFromRest;
        internal readonly double FlightBonus = source._flightBoostBonus, StartCost = source._startCost;
        internal readonly double _capacity = source._capacity;
        private readonly bool _hover = source._hover, _aircraft = source._aircraft, _ship = source._ship;
        private readonly double _inertia = source._inertia, _startupBonus = source._startupBonus,
            _consumption = source._consumption, _recovery = source._recovery, _overheatRecovery = source._overheatRecovery;

        internal double Inertia(bool driving, bool space, bool flying, bool tackling)
        {
            double t = _inertia;
            if (t < 0) t = _hover && !space ? (driving ? 0.48 : 0.64) : (driving ? 0.24 : 0.32);
            if (tackling) t = 0.025;
            if (_aircraft) t *= 1.5;
            else if (flying && !_ship) t *= 1.25;
            if (space) t *= 2 * (_aircraft ? 1.25 : _ship ? 1.1 : 1);
            return Math.Max(0.025, t);
        }

        // Hold and release use exactly the same heat math as ignition, systems
        // and melee. Return whether the heat ceiling restarted the cooldown.
        internal bool UpdateHeat(double delta, ref double heat, ref bool boosting, ref bool exhausted,
            bool space, bool flying, bool tackling, bool evading, bool allowed, bool unlimited,
            double consumption, double recovery)
        {
            bool overheated = false;
            double rate = boosting ? _consumption : -(exhausted ? _overheatRecovery : _recovery);
            if (rate > 0 && space) rate *= 0.75;
            rate *= rate > 0 ? consumption : recovery;
            if ((flying && !boosting) || tackling || evading) rate = 0;
            heat = Math.Clamp(heat + rate * delta, 0, _capacity);
            if (_capacity > 0 && heat >= _capacity && !unlimited)
            {
                exhausted = true;
                boosting = false;
                overheated = true;
            }
            if (heat == 0 || unlimited) exhausted = false;
            if (!allowed && !tackling && !exhausted)
            {
                heat = 0;
                boosting = false;
            }
            return overheated;
        }

        // Ground hover units accelerate through inertia without an initial kick.
        internal Vector2 Kick(Vector2 velocity, Vector2 direction, double facing,
            double speed, bool space, bool stunned, bool boosting)
        {
            if (!boosting || stunned || (_hover && !space)) return velocity;
            Vector2 heading = direction.IsZeroApprox() ? Vector2.FromAngle((float)facing) : direction.Normalized();
            return velocity + heading * (float)Math.Max(0, speed + _startupBonus - velocity.Dot(heading));
        }

    }

    internal struct DriveRow
    {
        internal DriveTable Table;
        internal Vector2 Start, Initial, Move, Aim, Knockback, Evade, ChannelTarget;
        internal double Facing, TackleDirection, Terrain, Elevation;
        internal Input Flags;
        internal Strike Attack;
        internal bool Tackling, Stunned, Shielded, Burning, Deployed;
        internal bool Unlimited, FullBoost, Held, Pending, Boosting, Exhausted;
        internal double SpeedFactor, Consumption, Recovery, Heat, Cooldown;

        internal Course Heading;
        internal bool Ignited, Guarding, Driving;
        internal double IgnitionHeat, Speed;
        internal Vector2 Target, Velocity, End;
    }

    // Capture after all commands and ability transitions. Motor state,
    // targeting and weapons expose typed values. Scene callbacks which
    // resolve an action lock are confined to this main-thread phase.
    internal void SampleDrive(Vector2 start, Vector2 initial, out DriveRow row)
    {
        Input flags = Commands(out var strike);
        double heading = _weapons.stream_heading;
        bool system = (flags & Input.System) != 0;
        row = new DriveRow
        {
            Table = _driveTable, Start = start, Initial = initial, Flags = flags, Attack = strike,
            Move = _state.order_move, Aim = double.IsFinite(heading) ? Vector2.FromAngle((float)heading) : _state.order_aim,
            Facing = _state.facing, Knockback = _state.knockback, Elevation = _state.elevation,
            Terrain = terrain_mobility(), Shielded = _state.shield_hp > 0,
            Tackling = _state.tackle_remaining > 0, Stunned = _state.stun_remaining > 0,
            Burning = _state.burn_remaining > 0, TackleDirection = _state.tackle_direction,
            ChannelTarget = (flags & Input.Channeling) != 0 ? _weapons.channel_target : default,
            Evade = (flags & Input.Evading) != 0 ? _state.evade_direction : default,
            Deployed = (flags & Input.Transformed) != 0 && _state.DeployedForm,
            Unlimited = system && _state.UnlimitedBoost, FullBoost = system && _state.FullBoost,
            SpeedFactor = system ? _state.SystemSpeed : 1, Consumption = system ? _state.BoostConsumption : 1,
            Recovery = system ? _state.BoostRecovery : 1, Heat = _state.boost_heat, Cooldown = boost_cooldown,
            Held = boost_held, Pending = boost_impulse_pending, Boosting = _state.boosting,
            Exhausted = _state.boost_exhausted
        };
    }

    internal static void SolveDrive(ref DriveRow row, double delta, float physicalStep)
    {
        Input input = row.Flags;
        var table = row.Table;
        bool space = (input & Input.Space) != 0;
        bool flying = (input & Input.Flying) != 0;
        bool pressed = (input & Input.Pressed) != 0;
        bool evading = (input & Input.Evading) != 0;
        bool locked = evading || (input & (Input.Channeling | Input.Special | Input.Clash)) != 0;
        bool previous = row.Boosting;
        double consumption = row.Consumption * (row.Burning ? 1.25 : 1.0);
        row.Cooldown = Math.Max(0, row.Cooldown - delta);
        if (pressed && !row.Held && (!row.Exhausted || row.Unlimited) && row.Cooldown == 0 &&
            table._capacity > 0 && table.Allowed && !row.Stunned && !locked)
        {
            row.Ignited = row.Boosting = row.Pending = true;
            double startCost = table.StartCost * (row.Burning ? 1.25 : 1.0);
            row.IgnitionHeat = row.Heat = Math.Min(table._capacity,
                row.Heat + (row.FullBoost ? table.StartCost * consumption : startCost));
        }
        if (!pressed || row.Stunned || locked)
        {
            row.Boosting = false;
            if (previous) row.Cooldown = 0.1;
        }
        if ((row.Heat != 0 || row.Boosting || row.Exhausted) &&
            table.UpdateHeat(delta, ref row.Heat, ref row.Boosting, ref row.Exhausted, space, flying,
                row.Tackling, evading, table.Allowed, row.Unlimited, consumption, row.Recovery))
            row.Cooldown = 0.1;
        if (row.Tackling) row.Boosting = true;
        SolveDirection(ref row, delta, physicalStep);
    }

    private static void SolveDirection(ref DriveRow row, double delta, float physicalStep)
    {
        var table = row.Table;
        Input flags = row.Flags;
        bool space = (flags & Input.Space) != 0;
        bool channel = (flags & Input.Channeling) != 0;
        bool melee = (flags & Input.Melee) != 0;
        bool drive = table.Vehicle && !row.Tackling && (flags & Input.DriveAxes) != 0;
        bool guard = (flags & (Input.Guard | Input.Attacking)) == Input.Guard && !row.Stunned;
        double turn = TurnRate(table.Turns[row.Boosting ? 1 : 0], space);
        var request = new Steering(row.Move, row.Aim, row.Facing, turn, row.Boosting);
        double forced = channel ? row.Start.AngleToPoint(row.ChannelTarget) : row.Tackling ? row.TackleDirection : 0;
        row.Heading = Steer(request, delta, table.Vehicle, drive, row.Stunned,
            (flags & Input.Special) != 0, melee, row.Tackling, channel, forced);
        if (channel) row.Boosting = guard = false;
        row.Guarding = guard;
        int column = (row.Boosting ? 6 : 0) + (row.Shielded ? 3 : 0) + row.Heading.Bearing;
        double speed = table.Speeds[column];
        if (row.Boosting && (flags & Input.Flying) != 0) speed += table.FlightBonus;
        if ((flags & Input.Scoped) != 0) speed *= 0.75;
        if (guard && !row.Boosting) speed *= 0.65;
        if (row.Tackling) speed *= 1.5;
        speed *= row.Terrain * row.SpeedFactor * (space ? 1.25 : 1);
        if (row.Deployed) speed = 0;
        row.Speed = speed;
        var direction = row.Heading.Direction;
        row.Target = table.Vehicle && !drive
            ? Vector2.FromAngle((float)row.Heading.Facing) * direction.Length() * (float)speed
            : direction * (float)speed;
        // Melee samples a live strike after publishing its new facing.
        if (!melee) SolveVelocity(ref row, delta, physicalStep, 1.0);
    }

    private static void SolveVelocity(ref DriveRow row, double delta, float physicalStep, double lunge)
    {
        var table = row.Table;
        bool flying = (row.Flags & Input.Flying) != 0;
        bool space = (row.Flags & Input.Space) != 0;
        var direction = row.Heading.Direction;
        if (row.Stunned) direction = row.Target = Vector2.Zero;
        row.Driving = direction.LengthSquared() > 0.001 || row.Boosting;
        double tau = table.Inertia(row.Driving, space, flying, row.Tackling);
        Vector2 velocity = lunge > 1 && direction.LengthSquared() > 0.001 && !row.Stunned
            ? row.Target : row.Initial.Lerp(row.Target, (float)(1 - Math.Exp(-delta / tau)));
        if (row.Pending)
            velocity = table.Kick(velocity, direction, row.Heading.Facing, row.Speed, space, row.Stunned, row.Boosting);
        if ((row.Flags & Input.Channeling) != 0)
            velocity = velocity.MoveToward(Vector2.Zero, (float)(525 * delta));
        if (!row.Driving && velocity.Length() < 0.5) velocity = Vector2.Zero;
        if ((row.Flags & Input.Evading) != 0)
        {
            int column = (row.Shielded ? 9 : 6) + Bearing(row.Evade, row.Heading.Facing);
            double thrust = table.Speeds[column] + (flying ? table.FlightBonus : 0);
            velocity = row.Evade * (float)thrust * (float)row.Terrain * (float)row.SpeedFactor * (space ? 1.25f : 1f);
        }
        row.Velocity = row.Knockback.LengthSquared() > 1 ? row.Knockback : velocity;
        row.End = row.Start + row.Velocity * physicalStep;
    }

    private int _pendingFootsteps;
    internal void DispatchSteps()
    {
        int count = _pendingFootsteps;
        _pendingFootsteps = 0;
        for (int i = 0; i < count; ++i)
        {
            using var details = new GDictionary();
            _actor.EmitSignal(Feedback, _actor, "footstep", details);
        }
    }

    // Commit only on the scene thread, in roster order. Effects can query
    // heat, facing and current weapon bones synchronously. Do not publish the
    // final heat or pose before the corresponding ignition/contact event.
    internal void ApplyDrive(ref DriveRow row, double delta, WarMotionSpace.MotionCosts? costs, bool deferredAudio = false)
    {
        ++_steps;
        long stamp = costs?.Start() ?? 0;
        if (costs != null) ++costs.Steps;
        bool pressed = (row.Flags & Input.Pressed) != 0;
        if (pressed && !row.Held)
            boost_initial_speed = row.Table.LaunchFromRest ? 0 : row.Initial.Length();
        if (row.Ignited)
        {
            boost_age = 0;
            boost_impulse_pending = true;
            _state.boosting = true;
            _state.boost_heat = row.IgnitionHeat;
            using var details = new GDictionary();
            _actor.EmitSignal(Feedback, _actor, "boostStart", details);
            var p = _actor.Position;
            var v = _actor.Velocity;
            if (p != row.Start || v != row.Initial || row.Facing != _state.facing ||
                row.Stunned != (_state.stun_remaining > 0) || row.Shielded != (_state.shield_hp > 0))
            {
                row.Start = p;
                row.Initial = v;
                row.Facing = _state.facing;
                row.Stunned = _state.stun_remaining > 0;
                row.Shielded = _state.shield_hp > 0;
                SolveDirection(ref row, delta, _space?.PhysicalStep ?? 0);
            }
        }
        double facing = row.Heading.Facing;
        if (row.Table.Vehicle) AimTurrets(row.Heading.Aim, facing, delta);
        _state.facing = facing;
        if ((row.Flags & Input.Melee) != 0)
        {
            double lunge = 1;
            Vector2 strike;
            if ((row.Flags & Input.Special) != 0)
                strike = _weapons.special_velocity(_weapons.special_stage, row.Attack.Age, facing);
            else
                _weapons.TryLunge(row.Attack.Slot, row.Attack.Stage, row.Attack.Age, row.Attack.Boosting,
                    facing, out lunge, out strike);
            row.Target = (row.Target + strike) * (float)lunge;
            SolveVelocity(ref row, delta, _space?.PhysicalStep ?? 0, lunge);
        }
        if (row.Knockback.LengthSquared() > 1)
            _state.knockback = row.Knockback.MoveToward(Vector2.Zero, (float)(525 * delta));
        if (_state.leaving_roof) _state.CheckRoof(row.Start);
        if (costs != null) stamp = costs.Record(ref costs.Input, stamp);
        bool direct = _space != null && _space.TryStep(_slot, _actor, row.Start, row.End);
        if (costs != null) stamp = costs.Record(ref costs.Queries, stamp);
        if (direct)
        {
            _space!.PublishClear(_slot, _actor, row.Start, row.Initial, row.Velocity, _bounds, ref row.End);
            if (costs != null)
            {
                ++costs.Clear;
                stamp = costs.Record(ref costs.Publish, stamp);
            }
        }
        else
        {
            if (row.Initial != row.Velocity) _actor.Velocity = row.Velocity;
            _actor.MoveAndSlide();
            row.End = _actor.Position;
            row.Velocity = _actor.Velocity;
            Vector2 bounded = row.End.Clamp(new Vector2(32, 32), _bounds);
            if (row.End != bounded) _actor.Position = row.End = bounded;
            if (costs != null)
            {
                ++costs.Contacts;
                stamp = costs.Record(ref costs.Slide, stamp);
            }
        }
        bool moving = !row.Stunned && row.Driving && row.Velocity.LengthSquared() > 25;
        _state.boosting = row.Boosting;
        _state.guarding = row.Guarding;
        float heading = _mounted ? (float)_state.body_facing() : (float)facing;
        if (heading != (float)row.Facing || _visual.Rotation != heading) _visual.Rotation = heading;
        Output result = 0;
        if (row.Boosting) result |= Output.Boost;
        if (row.Guarding || (row.Flags & Input.Counter) != 0) result |= Output.Guard;
        if (moving) result |= Output.Moving;
        int crossed = advance_steps(delta, moving && (row.Flags & Input.Space) == 0 && !row.Boosting && _canWalk, row.Elevation);
        boost_age += delta;
        boost_impulse_pending = false;
        boost_held = pressed;
        boost_cooldown = row.Cooldown;
        _state.boost_heat = row.Heat;
        _state.boost_exhausted = row.Exhausted;
        _pendingPose = (int)result;
        if (crossed != 0 || _pendingPose != _lastPose)
        {
            _lastPose = _pendingPose;
            _pendingPose = -1;
            _state.Rig.Motion((int)result);
            _pendingFootsteps = crossed;
            if (crossed != 0 && !deferredAudio)
            {
                DispatchSteps();
                row.End = _actor.Position;
                row.Velocity = _actor.Velocity;
            }
        }
        if (costs != null) costs.Record(ref costs.Pose, stamp);
    }
}
