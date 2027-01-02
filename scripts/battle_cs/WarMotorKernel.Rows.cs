using Godot;
using System;
using static ProjectWar.Battle.MotorFrame;
using Input = ProjectWar.Battle.MotorFrame.Input;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarMotorKernel
{
    // Rebuild when equipment, forms or broken parts change. No engine
    // handles may enter the worker snapshot, including the special actors.
    private DriveTable _driveTable = null!;

    // Capture after all commands and ability transitions. Motor state,
    // targeting and weapons expose typed values. Scene callbacks which
    // resolve an action lock are confined to this main-thread phase.
    internal void SampleDrive(Vector2 start, Vector2 initial, out DriveRow row)
    {
        Input flags = Commands(out var strike);
        double dash = _weapons.DashSpeed;
        // Keep ordinary map/actor collision resolution. Only the drive is forced.
        if (dash > 0) flags &= ~(Input.Melee | Input.Pressed | Input.Guard);
        double heading = _weapons.stream_heading;
        bool system = (flags & Input.System) != 0;
        row = new DriveRow
        {
            Table = _driveTable, Start = start, Initial = initial, Flags = flags, Attack = strike,
            Move = _state.order_move, Aim = dash > 0 ? default : double.IsFinite(heading) ? Vector2.FromAngle((float)heading) : _state.order_aim,
            Facing = _state.facing, Knockback = _state.knockback, Elevation = _state.elevation,
            Terrain = terrain_mobility(), Shielded = _state.shield_hp > 0,
            RushSpeed = dash > 0 ? dash : _state.tackle_remaining > 0 ? 1.5 : 0, Stunned = _state.stun_remaining > 0,
            Burning = _state.burn_remaining > 0, RushDirection = dash > 0 ? _state.facing : _state.tackle_direction,
            ChannelTarget = (flags & Input.Channeling) != 0 ? _weapons.channel_target : default,
            Evade = (flags & Input.Evading) != 0 ? _state.evade_direction : default,
            Deployed = (flags & Input.Transformed) != 0 && _state.DeployedForm,
            Unlimited = system && _state.UnlimitedBoost, FullBoost = system && _state.FullBoost,
            BoostBonus = system ? _state.BoostSpeedBonus * _panelBoostScale : 0,
            SpeedFactor = system ? _state.SystemSpeed : 1, Consumption = system ? _state.BoostConsumption : 1,
            Recovery = system ? _state.BoostRecovery : 1, Heat = _state.boost_heat, Cooldown = boost_cooldown,
            Held = boost_held, Pending = boost_impulse_pending, Boosting = _state.boosting,
            Exhausted = _state.boost_exhausted
        };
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
