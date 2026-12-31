using Godot;
using System;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

/// <summary>Fixed-tick movement. The scene remains authoritative for collisions,
/// inputs, replication and feedback. Cache equipment data only until reconfigure.</summary>
public partial class WarMotorKernel : RefCounted
{
    private readonly record struct Turret(Variant Bone, double Idle, double Arc);

    private WarMotionSpace? _space;
    private int _slot;
    internal void BindSpace(WarMotionSpace space, int slot)
    {
        _space = space;
        _slot = slot;
    }

    private Node _motor = null!;
    private CharacterBody2D _actor = null!;
    private Node _weapons = null!;
    private Node _abilities = null!;
    private float[] _turns = [], _speeds = [];
    private Turret[] _turrets = [];
    private Vector2 _bounds;
    private bool _hover, _vehicle, _aircraft, _ship, _canWalk;
    private double _flightBoostBonus, _capacity, _startCost, _consumption, _recovery, _overheatRecovery, _inertia;

    private static readonly StringName Active = "active", MoveLunge = "lunge_velocity",
        LungeFactor = "boost_lunge_multiplier", ChannelTarget = "channel_target",
        EvasionVelocity = "evasion_velocity", Knockback = "knockback", TurretAngles = "turret_angles",
        TackleDirection = "tackle_direction", Facing = "facing", TransformSpec = "transform_spec",
        ApplyImpulse = "apply_start_impulse",
        BoostStart = "_motor_ignition", Roof = "roof_exit", CheckRoof = "_check_roof";
    private const double Degrees = Math.PI / 180;
    private static readonly bool Classic = Array.IndexOf(OS.GetCmdlineUserArgs(), "--classic-crowd") >= 0;

    public void configure_motor(Node motor)
    {
        _motor = motor;
        _actor = (CharacterBody2D)motor.Get("actor").AsGodotObject();
        _weapons = (Node)_actor.Get("arsenal").AsGodotObject();
        _abilities = (Node)_actor.Get("abilities").AsGodotObject();
        _bounds = motor.Get("bounds").AsVector2();
        _turns = motor.Get("turns").AsFloat32Array();
        _speeds = motor.Get("speeds").AsFloat32Array();
        _flightBoostBonus = motor.Get("flight_boost_bonus").AsDouble();
        _capacity = motor.Get("boost_capacity").AsDouble();
        _startCost = motor.Get("boost_start_use").AsDouble();
        _consumption = motor.Get("boost_use").AsDouble();
        _recovery = motor.Get("boost_recover").AsDouble();
        _overheatRecovery = motor.Get("boost_overheat_recover").AsDouble();
        _inertia = motor.Get("vehicle_inertia").AsDouble();
        _hover = motor.Get("hover").AsBool();
        using var vehicle = motor.Get("vehicle").AsGodotDictionary();
        _vehicle = vehicle.Count != 0;
        string type = motor.Get("vehicle_type").AsString();
        _aircraft = type == "aircraft";
        _ship = type == "ship";
        _canWalk = !_hover && !motor.Get("tank").AsBool() && !_aircraft && !_ship;
        using var turrets = motor.Get("turrets").AsGodotArray();
        _turrets = new Turret[turrets.Count];
        for (int i = 0; i < _turrets.Length; i++)
        {
            using var t = turrets[i].AsGodotDictionary();
            _turrets[i] = new Turret(t["bone"], Number(t, "idleDir", 0) * Degrees,
                Number(t, "arc", 180) * Degrees);
        }
    }

    private static double Number(GDictionary source, Variant key, double fallback) =>
        source.TryGetValue(key, out var v) ? v.AsDouble() : fallback;

    private static double Wrap(double angle) => angle - Math.Tau * Math.Floor((angle + Math.PI) / Math.Tau);
    private static double Turn(double from, double to, double max) =>
        from + Math.Clamp(Wrap(to - from), -max, max);

    private void AimTurrets(double aim, double facing, double delta)
    {
        if (_turrets.Length == 0) return;
        using var angles = _actor.Get(TurretAngles).AsGodotDictionary();
        foreach (var turret in _turrets)
        {
            double relative = Wrap(aim - facing - turret.Idle);
            double target = turret.Idle + Math.Clamp(relative, -turret.Arc, turret.Arc);
            angles[turret.Bone] = Turn(Number(angles, turret.Bone, turret.Idle), target, Math.PI * delta);
        }
    }

    private double Inertia(bool driving, bool space, bool flying, bool tackling)
    {
        double t = _inertia;
        if (t < 0) t = _hover && !space ? (driving ? 0.48 : 0.64) : (driving ? 0.24 : 0.32);
        if (tackling) t = 0.025;
        if (_aircraft) t *= 1.5;
        else if (flying && !_ship) t *= 1.25;
        if (space) t *= 2 * (_aircraft ? 1.25 : _ship ? 1.1 : 1);
        return Math.Max(0.025, t);
    }

    // Matches InputFlag in unit_motor.gd.
    [Flags]
    private enum Input
    {
        Boosting = 1 << 0,
        Exhausted = 1 << 1,
        Pressed = 1 << 2,
        Held = 1 << 3,
        Space = 1 << 4,
        Flying = 1 << 5,
        Stunned = 1 << 6,
        System = 1 << 7,
        Burning = 1 << 8,
        Channeling = 1 << 9,
        Special = 1 << 10,
        Clash = 1 << 11,
        Tackling = 1 << 12,
        Allowed = 1 << 13,
        Guard = 1 << 14,
        Melee = 1 << 15,
        Shield = 1 << 16,
        Scoped = 1 << 17,
        Transformed = 1 << 18,
        Pending = 1 << 19,
        Evading = 1 << 20,
        DriveAxes = 1 << 21,
    }

    // Valid for one step only. Special finishers use their live custom
    // motion through the original callbacks.
    private WarWeaponController? _strikeController;
    private int _strikeSlot, _strikeStage;
    private double _strikeAge;
    private bool _boostLunge;

    public void prepare_strike(WarWeaponController controller, int slot, int stage,
        double elapsed, bool boosting)
    {
        _strikeController = controller;
        _strikeSlot = slot;
        _strikeStage = stage;
        _strikeAge = elapsed;
        _boostLunge = boosting;
    }

    // One typed result instead of a second cross-language call with nine
    // boxed arguments. Keep the per-motor scratch space across physics ticks.
    private readonly double[] _result = new double[4];
    [Flags]
    private enum Output { Boost = 1, Exhausted = 2, Guard = 4, Moving = 8, Walking = 16 }

    // The common cruise case has no boost resource transition. Return only
    // the flags rather than marshaling a packed double array for every walker.
    // Same integrator, collision solver, facing and footstep test as step_motor.
    public int cruise(double delta, Vector2 move, Vector2 aim, double facing, double terrain, int flags)
    {
        // Only flags allowed by unit_motor.CRUISE_INPUTS can skip the boost
        // state machine. Preserve the full path for other direct callers.
        const Input cruise = Input.Allowed | Input.Shield | Input.Space | Input.Scoped | Input.Guard |
            Input.DriveAxes | Input.Stunned | Input.Flying | Input.Burning | Input.Held;
        var input = (Input)flags;
        if (Classic || (input & ~cruise) != 0)
        {
            step_motor(delta, move, aim, facing, 0, 0, 0, terrain, Vector2.Zero, flags);
            return (int)_result[0];
        }
        return (int)Integrate(delta, move, aim, facing, terrain, Vector2.Zero, input, false, false, false, 1);
    }

    public double[] step_motor(double delta, Vector2 move, Vector2 aimVector, double facing,
        double heat, double cooldown, double age, double terrain, Vector2 knockback, int flags)
    {
        Input input = (Input)flags;
        bool boosting = (input & Input.Boosting) != 0;
        bool exhausted = (input & Input.Exhausted) != 0;
        bool pressed = (input & Input.Pressed) != 0;
        bool flying = (input & Input.Flying) != 0;
        bool space = (input & Input.Space) != 0;
        bool stunned = (input & Input.Stunned) != 0;
        bool pending = (input & Input.Pending) != 0;
        double consumption = 1, recovery = 1, speedBonus = 1;
        bool unlimited = false, fullBoost = false;
        if ((input & Input.System) != 0)
        {
            using var active = _abilities.Get(Active).AsGodotDictionary();
            if (active.TryGetValue("type", out var id))
            {
                var type = id.AsString();
                unlimited = type == "overboost" && !active.ContainsKey("selfDestruct");
                fullBoost = type == "fullboost";
            }
            consumption = Number(active, "boostConsumptionMultiplier", 1);
            recovery = Number(active, "boostRecoveryMultiplier", 1);
            speedBonus = Number(active, "speedMultiplier", 1);
        }

        if ((input & Input.Burning) != 0) consumption *= 1.25;
        bool previous = boosting;
        bool tackling = (input & Input.Tackling) != 0;
        bool allowed = (input & Input.Allowed) != 0;
        bool evading = (input & Input.Evading) != 0;
        bool locked = evading || (input & (Input.Channeling | Input.Special | Input.Clash)) != 0;
        cooldown = Math.Max(0, cooldown - delta);
        if (pressed && (input & Input.Held) == 0 && (!exhausted || unlimited) && cooldown == 0 && _capacity > 0 &&
            allowed && !stunned && !locked)
        {
            boosting = true;
            age = 0;
            // UnitAbilities.boost_action_cost applies the system discount
            // to ignition only during full boost, not overboost or EXAM.
            double startCost = (input & Input.Burning) != 0 ? _startCost * 1.25 : _startCost;
            heat = Math.Min(_capacity, heat + (fullBoost ? _startCost * consumption : startCost));
            pending = true;
            _motor.Call(BoostStart, heat);
        }
        if (!pressed || stunned || locked)
        {
            boosting = false;
            if (previous) cooldown = 0.1;
        }
        age += delta;
        double rate = boosting ? _consumption : -(exhausted ? _overheatRecovery : _recovery);
        if (rate > 0 && space) rate *= 0.75;
        rate *= rate > 0 ? consumption : recovery;
        if ((flying && !boosting) || tackling || evading) rate = 0;
        heat = Math.Clamp(heat + rate * delta, 0, _capacity);
        if (_capacity > 0 && heat >= _capacity && !unlimited)
        {
            exhausted = true;
            boosting = false;
            cooldown = 0.1;
        }
        if (heat == 0 || unlimited) exhausted = false;
        if (!allowed && !tackling && !exhausted)
        {
            heat = 0;
            boosting = false;
        }
        if (tackling) boosting = true;

        var result = Integrate(delta, move, aimVector, facing, terrain, knockback, input, boosting, exhausted, pending, speedBonus);
        _result[0] = (int)result;
        _result[1] = heat;
        _result[2] = age;
        _result[3] = cooldown;
        return _result;
    }

    // Both paths share steering, acceleration, collision and step events.
    private Output Integrate(double delta, Vector2 move, Vector2 aimVector, double facing,
        double terrain, Vector2 knockback, Input input, bool boosting, bool exhausted, bool pending, double speedBonus)
    {
        double originalFacing = facing;
        bool flying = (input & Input.Flying) != 0;
        bool space = (input & Input.Space) != 0;
        bool stunned = (input & Input.Stunned) != 0;
        bool channeling = (input & Input.Channeling) != 0;
        bool special = (input & Input.Special) != 0;
        bool tackling = (input & Input.Tackling) != 0;
        bool evading = (input & Input.Evading) != 0;
        bool guarding = (input & Input.Guard) != 0 && !stunned;
        double turn = _turns[boosting ? 1 : 0] * (space ? 1.25 : 1);
        bool drive = _vehicle && !tackling && (input & Input.DriveAxes) != 0;
        Vector2 direction = move.LimitLength();
        if (boosting && direction.IsZeroApprox()) direction = Vector2.FromAngle((float)facing);
        if (tackling)
        {
            facing = _actor.Get(TackleDirection).AsDouble();
            direction = Vector2.FromAngle((float)facing);
        }
        if (channeling)
        {
            direction = Vector2.Zero;
            boosting = guarding = false;
            facing = _actor.Position.AngleToPoint(_weapons.Get(ChannelTarget).AsVector2());
        }
        bool melee = (input & Input.Melee) != 0;
        double aim = aimVector.LengthSquared() > 0.001 && !special ? aimVector.Angle() : facing;
        if (_vehicle)
        {
            if (drive)
            {
                direction = Vector2.Zero;
                if (!channeling && !stunned)
                {
                    facing = Wrap(facing + move.X * turn * delta);
                    direction = Vector2.FromAngle((float)facing) * -move.Y;
                }
            }
            else if (direction.LengthSquared() > 0.001) facing = Turn(facing, direction.Angle(), turn * delta);
            AimTurrets(aim, facing, delta);
        }
        else facing = Turn(facing, aim, turn * delta * (melee ? 0.5 : 1));

        double relative = Math.Abs(Wrap(direction.Angle() - facing));
        int bearing = relative < Math.PI * 0.25 ? 0 : relative > Math.PI * 0.75 ? 2 : 1;
        int index = (boosting ? 6 : 0) + ((input & Input.Shield) != 0 ? 3 : 0) + bearing;
        double speed = _speeds[index];
        if (boosting && flying) speed += _flightBoostBonus;
        if ((input & Input.Scoped) != 0) speed *= 0.75;
        if (guarding && !boosting) speed *= 0.65;
        if (tackling) speed *= 1.5;
        speed *= terrain * speedBonus * (space ? 1.25 : 1);
        if ((input & Input.Transformed) != 0)
        {
            using var spec = _abilities.Get(TransformSpec).AsGodotDictionary();
            if (spec.TryGetValue("deploymentMode", out var deployed) && deployed.AsBool()) speed = 0;
        }
        Vector2 target = _vehicle && !drive
            ? Vector2.FromAngle((float)facing) * direction.Length() * (float)speed
            : direction * (float)speed;
        // Special actions and engine callbacks can observe facing immediately.
        if (originalFacing != facing || pending) _actor.Set(Facing, facing);
        double lunge = 1;
        if (melee)
        {
            Vector2 strike;
            if (_strikeController == null || !_strikeController.TryLunge(_strikeSlot, _strikeStage,
                    _strikeAge, _boostLunge, facing, out lunge, out strike))
            {
                lunge = _weapons.Call(LungeFactor).AsDouble();
                strike = _weapons.Call(MoveLunge).AsVector2();
            }
            target = (target + strike) * (float)lunge;
        }
        _strikeController = null;
        if (stunned) direction = target = Vector2.Zero;
        bool driving = direction.LengthSquared() > 0.001 || boosting;
        double tau = Inertia(driving, space, flying, tackling);
        Vector2 velocity = lunge > 1 && direction.LengthSquared() > 0.001 && !stunned
            ? target : _actor.Velocity.Lerp(target, (float)(1 - Math.Exp(-delta / tau)));
        if (pending)
        {
            _actor.Velocity = velocity;
            _actor.Set("boosting", boosting);
            _motor.Call(ApplyImpulse, direction, speed);
            velocity = _actor.Velocity;
        }
        if (channeling) velocity = velocity.MoveToward(Vector2.Zero, (float)(525 * delta));
        if (!driving && velocity.Length() < 0.5) velocity = Vector2.Zero;
        if (evading) velocity = _motor.Call(EvasionVelocity).AsVector2();
        if (knockback.LengthSquared() > 1)
        {
            velocity = knockback;
            _actor.Set(Knockback, knockback.MoveToward(Vector2.Zero, (float)(525 * delta)));
        }
        if (_actor.HasMeta(Roof)) _motor.Call(CheckRoof);
        _actor.Velocity = velocity;
        Vector2 position = default;
        bool direct = _space != null && _space.TryStep(_slot, _actor, velocity, out position);
        if (!direct)
        {
            _actor.MoveAndSlide();
            position = _actor.Position;
        }
        Vector2 bounded = position.Clamp(new Vector2(32, 32), _bounds);
        if (position != bounded) _actor.Position = bounded;
        // A proven clear translation cannot alter velocity. Engine contacts
        // may slide or stop, so only read it back on the fallback path.
        bool moving = !stunned && driving && (direct ? velocity : _actor.Velocity).LengthSquared() > 25;
        Output result = 0;
        if (boosting) result |= Output.Boost;
        if (exhausted) result |= Output.Exhausted;
        if (guarding) result |= Output.Guard;
        if (moving) result |= Output.Moving;
        if (moving && !space && !boosting && _canWalk) result |= Output.Walking;
        return result;
    }
}
