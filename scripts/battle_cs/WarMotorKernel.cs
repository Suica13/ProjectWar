using Godot;
using System;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

/// <summary>Fixed-tick movement from the live unit and weapon state. Collision
/// commits and feedback keep actor order. Only the pose flags can be deferred.</summary>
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

    private long _steps;
    public long steps() => _steps;
    private CharacterBody2D _actor = null!;
    private WarWeaponController _weapons = null!;
    private readonly float[] _turns = new float[2], _speeds = new float[12];
    private Turret[] _turrets = [];
    private Vector2 _bounds;
    private bool _hover, _vehicle, _aircraft, _ship, _canWalk;
    internal bool Hover => _hover;
    internal bool IsTank { get; private set; }
    internal bool Flies => _aircraft || _ship;
    internal double CruiseHeight { get; private set; }
    private double _startupBonus, _flightBoostBonus, _capacity, _startCost, _consumption, _recovery, _overheatRecovery, _inertia;

    private static readonly Variant BoostLunge = "boost_lunge";
    private const double Degrees = Math.PI / 180;

    private WarUnitState _state = null!;
    private Node2D _visual = null!;
    private bool _allowed, _mounted, _launchFromRest, _canStep;
    private double _accel, _hold, _decel, _footCycle;
    private double[] _contacts = [];
    private bool _airborneVehicle, _flightWeapons;
    private double _ground = 1, _air = 1, _water = 1, _orbit = 1, _forest = 1, _mountain = 1;
    private int _pendingPose = -1, _lastPose = -1;
    private static readonly string[] Bearings = ["Front", "Side", "Back"];
    private static readonly StringName Feedback = "feedback";

    // The owner's public/network properties proxy these live values. An
    // authoritative correction replaces them before the next motion tick.
    public double boost_initial_speed { get; set; }
    public bool boost_impulse_pending { get; set; }
    public bool boost_held { get; set; }
    public double boost_age { get; set; }
    public double boost_cooldown { get; set; }
    public double foot_clock { get; set; }
    public bool boost_pose { get; private set; }

    private static GDictionary Section(GDictionary data, string key) =>
        data.TryGetValue(key, out var item) && item.VariantType == Variant.Type.Dictionary
            ? item.AsGodotDictionary() : new GDictionary();

    private static Godot.Collections.Array ListOf(GDictionary data, string key) =>
        data.TryGetValue(key, out var item) && item.VariantType == Variant.Type.Array
            ? item.AsGodotArray() : new Godot.Collections.Array();

    private static string Text(GDictionary data, string key) =>
        data.TryGetValue(key, out var item) ? item.AsString() : "";

    // The catalog's shared unit converter supplies world units and base
    // turns. Apply equipment, bearing and breakage exactly once per rebuild.
    public void configure_motor(Node motor, GDictionary model, GDictionary broken,
        double speedScale, double equipmentDelta, double panelScale, double turnMove,
        double turnBoost, bool mounted, double carrierMove, double carrierBoost)
    {
        _actor = (CharacterBody2D)motor.Get("actor").AsGodotObject();
        _state = (WarUnitState)_actor.Get("state_kernel").AsGodotObject();
        _visual = (Node2D)_actor.Get("visual").AsGodotObject();
        _weapons = _state.Weapons;
        using var config = _actor.Get("config").AsGodotDictionary();
        _flightWeapons = config.TryGetValue("flight_weapons", out var flight) && flight.AsBool();
        _pendingPose = _lastPose = -1;
        _bounds = motor.Get("bounds").AsVector2();
        _mounted = mounted;
        using var unit = Section(model, "unit");
        using var mobility = Section(unit, "mobility");
        using var duel = Section(unit, "duel");
        using var presentation = Section(unit, "presentation");
        using var chassis = Section(unit, "vehicleController");
        using var vehicle = motor.Get("vehicle").AsGodotDictionary();
        string id = Text(unit, "id"), type = Text(vehicle, "type");
        _vehicle = vehicle.Count != 0;
        Pilot = id == "Pilot";
        _aircraft = type == "aircraft";
        _ship = type == "ship";
        _inertia = Number(vehicle, "inertia", mounted ? 0.25 : -1);
        bool tank = Text(presentation, "movement") == "tank" || Text(chassis, "type") == "tank" ||
            id.StartsWith("RX_75", StringComparison.Ordinal) || id is "RMV_1" or "RTX_440" or "Type61";
        IsTank = tank;
        CruiseHeight = Number(vehicle, "flightHeight", 30);
        _allowed = !tank || id is "RX_75" or "RX_75R";
        bool forced = false, hover = false;
        using var abilities = ListOf(unit, "abilities");
        foreach (var row in abilities)
        {
            using var spec = row.AsGodotDictionary();
            string tag = Text(spec, "id");
            forced |= tag == "forced_injection";
            hover |= tag == "hover_movement";
        }
        _hover = hover && !mounted;
        bool tracks = (tank && !hover) || id is "MS_06V" or "YMT_05";
        double skirt = hover ? 1.0 : 0;
        using var layers = ListOf(unit, "layers");
        foreach (var row in layers)
        {
            using var layer = row.AsGodotDictionary();
            string texture = Text(layer, "texture");
            if (!(texture == "HoverMove_1.png" || texture.EndsWith("/HoverMove_1.png", StringComparison.Ordinal)) ||
                (layer.TryGetValue("hidden", out var hidden) && hidden.AsBool())) continue;
            skirt = Math.Clamp(Number(layer, "scale", 0.35) / 0.35, 0.4, 3.0);
            break;
        }
        using var tags = ListOf(unit, "unitTags");
        _airborneVehicle = mounted || _aircraft || (_ship && tags.Contains("Aircraft"));
        motor.Set("airborne_vehicle", _airborneVehicle);
        motor.Set("vehicle_inertia", _inertia);
        TrackAudio = tracks;
        motor.Set("track_audio", tracks);
        motor.Set("tank", tank);
        motor.Set("boost_allowed", _allowed);
        motor.Set("hover", _hover);
        motor.Set("hover_skirt", skirt);
        motor.Set("forced_injection", forced);

        int legs = (broken.ContainsKey("leftLeg") ? 1 : 0) + (broken.ContainsKey("rightLeg") ? 1 : 0);
        int arms = (broken.ContainsKey("leftArm") ? 1 : 0) + (broken.ContainsKey("rightArm") ? 1 : 0);
        double walk = 1.0 - legs * 0.10, turn = walk - arms * 0.05;
        double thrust = broken.ContainsKey("backpack") ? 0.75 : 1.0;
        boost_pose = _allowed && legs > 0;
        _canWalk = !_hover && !tank && !_aircraft && !_ship;
        _canStep = !tracks && !boost_pose && id != "Pilot";
        using var animation = Section(model, "animations");
        using var stride = Section(animation, "OnMovingWalk");
        using var audio = Section(model, "audio");
        using var footsteps = Section(audio, "footstep");
        _footCycle = tank ? 0.6 : Number(stride, "duration", 0.95);
        if (tank) _contacts = [0.0];
        else if (footsteps.ContainsKey("contacts"))
        {
            using var contacts = ListOf(footsteps, "contacts");
            _contacts = new double[contacts.Count];
            for (int i = 0; i < contacts.Count; ++i) _contacts[i] = contacts[i].AsDouble();
        }
        else _contacts = [0.25, 0.75];

        _capacity = Number(unit, "boostCapacity", 100);
        _startCost = Number(duel, "boostFuelStartUse", 20);
        _consumption = Number(duel, "boostFuelUsePerSecond", 10);
        _recovery = Number(duel, "boostRecoverSpeed", 25) * thrust;
        _overheatRecovery = Number(duel, "boostOverHeatRecoverSpeed", 35) * thrust;
        _startupBonus = (forced ? 75 : 50) * panelScale * thrust;
        _flightBoostBonus = 50 * panelScale * thrust;
        _launchFromRest = mobility.TryGetValue("boostStartForceFromRest", out var rest) && rest.AsBool();
        _accel = Math.Max(0, Number(mobility, "boostStartForceAccelerationTime", 0));
        _hold = Math.Max(0, Number(mobility, "boostStartForceHoldTime", 0));
        _decel = Math.Max(0, Number(mobility, "boostStartForceDecelerationTime", 0));
        motor.Set("boost_capacity", _capacity);
        motor.Set("boost_start_use", _startCost);
        motor.Set("boost_use", _consumption);
        motor.Set("boost_recover", _recovery);
        motor.Set("boost_overheat_recover", _overheatRecovery);
        motor.Set("startup_bonus", _startupBonus);
        motor.Set("flight_boost_bonus", _flightBoostBonus);

        using var shield = Section(mobility, "shield");
        for (int mode = 0; mode <= 1; ++mode)
        {
            // Preserve the authored float32 table rounding before penalties.
            float angle = (float)(mode == 0 ? turnMove : turnBoost);
            _turns[mode] = mounted ? angle : (float)(angle * turn);
            if (mounted)
            {
                Array.Fill(_speeds, (float)(mode == 0 ? carrierMove : carrierBoost), mode * 6, 6);
                continue;
            }
            string prefix = mode == 0 ? "move" : "boost";
            string shieldKey = mode == 0 ? "shieldMoveSpeed" : "shieldBoostSpeed";
            double speed = Number(mobility, prefix + "Speed", 1);
            double guarded = speed * Number(shield, shieldKey + "PerBuff", 1) + Number(shield, shieldKey + "FixedBuff", 0);
            for (int b = 0; b < 3; b++)
            {
                double modifier = Number(mobility, prefix + Bearings[b] + "SpeedModifier", 1);
                for (int sh = 0; sh <= 1; sh++)
                {
                    double value = (sh == 0 ? speed : guarded) * speedScale * modifier;
                    if (mode == 1) value = Math.Max(0, value + equipmentDelta);
                    _speeds[mode * 6 + sh * 3 + b] = (float)((float)value * (mode == 0 ? walk : thrust));
                }
            }
        }
        motor.Set("speeds", _speeds);
        motor.Set("turns", _turns);
        _driveTable = new DriveTable(this);
        using var turrets = ListOf(vehicle, "turrets");
        _turrets = new Turret[turrets.Count];
        for (int i = 0; i < _turrets.Length; i++)
        {
            using var t = turrets[i].AsGodotDictionary();
            _turrets[i] = new Turret(t["bone"], Number(t, "idleDir", 0) * Degrees,
                Number(t, "arc", 180) * Degrees);
        }
    }

    // Read editor/import percentages once per equipment change. The current
    // terrain is sampled by the world immediately before the ordered step.
    public void configure_terrain(GDictionary stats)
    {
        double Gain(string key) => Math.Max(0, Number(stats, key, 100)) * 0.01;
        _ground = Gain("ground");
        _air = Gain("air");
        _water = Gain("water");
        _orbit = Gain("space");
        _forest = Gain("forest");
        _mountain = Gain("mountain");
    }

    public double terrain_mobility()
    {
        if (_state.in_space) return _orbit;
        if (_airborneVehicle) return _air;
        if (_state.submerged) return _water;
        if (_state.flying) return _air;
        return _state.terrain_kind switch
        {
            "ground" => _ground,
            "forest" => _forest,
            "mountain" => _mountain,
            _ => 1.0
        };
    }

    public double startup_speed(double cruise, double age)
    {
        if (_accel <= 0 || _startupBonus <= 0 || age >= _accel + _hold + _decel) return cruise;
        double peak = cruise + _startupBonus;
        if (age < _accel) return boost_initial_speed + (peak - boost_initial_speed) * age / _accel;
        if (age < _accel + _hold) return peak;
        return peak + (cruise - peak) * ((age - _accel - _hold) / Math.Max(0.001, _decel));
    }

    private static double Number(GDictionary source, Variant key, double fallback) =>
        source.TryGetValue(key, out var v) ? v.AsDouble() : fallback;

    private static double Wrap(double angle) => angle - Math.Tau * Math.Floor((angle + Math.PI) / Math.Tau);
    private static double Turn(double from, double to, double max) =>
        from + Math.Clamp(Wrap(to - from), -max, max);

    private void AimTurrets(double aim, double facing, double delta)
    {
        if (_turrets.Length == 0) return;
        var angles = _state.turret_angles;
        foreach (var turret in _turrets)
        {
            double relative = Wrap(aim - facing - turret.Idle);
            double target = turret.Idle + Math.Clamp(relative, -turret.Arc, turret.Arc);
            angles[turret.Bone] = Turn(Number(angles, turret.Bone, turret.Idle), target, Math.PI * delta);
        }
    }

    // Snapshot commands before feedback callbacks can alter the current action.
    [Flags]
    internal enum Input
    {
        Pressed = 1 << 0, Space = 1 << 1, Flying = 1 << 2, System = 1 << 3,
        Channeling = 1 << 4, Special = 1 << 5, Clash = 1 << 6, Guard = 1 << 7,
        Melee = 1 << 8, Scoped = 1 << 9, Transformed = 1 << 10, Evading = 1 << 11,
        DriveAxes = 1 << 12, Attacking = 1 << 13, Counter = 1 << 14
    }

    internal readonly record struct Strike(int Slot, int Stage, double Age, bool Boosting);

    [Flags]
    private enum Output { Boost = 1, Guard = 2, Moving = 4 }

    private Input Commands(out Strike strike)
    {
        strike = default;
        Input input = 0;
        if (_state.in_space) input |= Input.Space;
        else if (_state.flying) input |= Input.Flying;
        if (_state.active_system) input |= Input.System;
        if (_weapons.Channeling) input |= Input.Channeling;
        if (_weapons.special_stage.Count != 0) input |= Input.Special;
        if (_state.order_guard)
        {
            input |= Input.Guard;
            if (_weapons.attacking) input |= Input.Attacking;
        }
        int combo = _weapons.combo;
        if (combo >= 0)
        {
            input |= Input.Melee;
            bool lunge = _weapons.melee_payload.TryGetValue(BoostLunge, out var enabled) && enabled.AsBool();
            strike = new Strike(_weapons.combo_slot, combo, _weapons.combo_age, lunge);
        }
        if (_weapons.counter_stance) input |= Input.Counter;
        if (_state.order_boost)
        {
            input |= Input.Pressed;
            // Clash only vetoes a held/restarted boost. With no input,
            // SolveDrive releases it unconditionally.
            if (_state.clash.Count != 0) input |= Input.Clash;
        }
        if (_state.order_scoped) input |= Input.Scoped;
        if (_state.evasion > 0) input |= Input.Evading;
        if (_state.drive_axes) input |= Input.DriveAxes;
        if (_state.transformed && !_flightWeapons) input |= Input.Transformed;
        return input;
    }

    // Editor tools and isolated ticks use the same path, with immediate pose
    // publication. The battle tick carries the three flags to its pose callback.
    public void step_motor(double delta)
    {
        Vector2 end = Step(delta);
        // Isolated previews and contact tests have no external roster loop.
        if (_space != null && _space.Collecting) _space.Committed(_slot, _actor, end);
        _state.Rig.Motion(FlushPose());
    }

    internal int FlushPose()
    {
        int pose = _pendingPose;
        _pendingPose = -1;
        // A weapon event may have entered a clash or killed its owner after
        // the sweep. Their presentation must not be overwritten by stale motion.
        return pose < 0 || _state.hp <= 0 || _state.clash.Count != 0 ? -1 : pose;
    }

    internal Vector2 Step(double delta) => Step(delta, _actor.Position);

    internal Vector2 Step(double delta, Vector2 start)
    {
        // Prediction and editor callers supply a single row to the same
        // integration and contact code used by the ordered battlefield.
        SampleDrive(start, _actor.Velocity, out var row);
        SolveDrive(ref row, delta, _space?.PhysicalStep ?? 0);
        ApplyDrive(ref row, delta, _space?.Costs);
        return row.End;
    }

    public int advance_steps(double delta, bool walking, double elevation)
    {
        if (!walking || !_canStep || elevation > 1.1 || _footCycle <= 0)
        {
            foot_clock = 0;
            return 0;
        }
        double previous = foot_clock;
        foot_clock += delta;
        int crossed = 0;
        foreach (double at in _contacts)
            if (Math.Floor((foot_clock - at) / _footCycle) > Math.Floor((previous - at) / _footCycle))
                crossed++;
        return crossed;
    }

    public void brake_motor(double delta) => Brake(delta);

    internal void Brake(double delta)
    {
        bool space = _state.in_space;
        Vector2 velocity = _actor.Velocity;
        if (velocity.IsZeroApprox())
        {
            if (velocity != Vector2.Zero) _actor.Velocity = Vector2.Zero;
            return;
        }
        _actor.Velocity = velocity.MoveToward(Vector2.Zero, (float)((space ? 262.5 : 525) * delta));
        _actor.MoveAndSlide();
    }

    private static int Bearing(Vector2 direction, double facing)
    {
        double angle = Math.Abs(Wrap(direction.Angle() - facing));
        return angle < Math.PI * 0.25 ? 0 : angle > Math.PI * 0.75 ? 2 : 1;
    }

    internal readonly record struct Course(Vector2 Direction, double Facing, double Aim, int Bearing);
    internal readonly record struct Steering(Vector2 Move, Vector2 Aim, double Facing, double Turn, bool Boosting);

    // Numerical only. Worker planning, ordered corrections, prediction and
    // special actions use identical direction, turning and speed-table math.
    internal static Course Steer(in Steering input, double delta, bool vehicle = false,
        bool drive = false, bool stunned = false, bool special = false, bool melee = false,
        bool tackling = false, bool channeling = false, double forcedHeading = 0)
    {
        double facing = input.Facing;
        var direction = input.Move.LimitLength();
        if (input.Boosting && direction.IsZeroApprox()) direction = Vector2.FromAngle((float)facing);
        if (tackling || channeling)
        {
            facing = forcedHeading;
            direction = channeling ? Vector2.Zero : Vector2.FromAngle((float)facing);
        }
        double aim = input.Aim.LengthSquared() > 0.001 && !special ? input.Aim.Angle() : facing;
        if (vehicle)
        {
            if (drive)
            {
                direction = Vector2.Zero;
                if (!channeling && !stunned)
                {
                    facing = Wrap(facing + input.Move.X * input.Turn * delta);
                    direction = Vector2.FromAngle((float)facing) * -input.Move.Y;
                }
            }
            else if (direction.LengthSquared() > 0.001)
                facing = Turn(facing, direction.Angle(), input.Turn * delta);
        }
        else facing = Turn(facing, aim, input.Turn * delta * (melee ? 0.5 : 1));
        return new Course(direction, facing, aim, Bearing(direction, facing));
    }

    internal static double TurnRate(float baseTurn, bool space) => baseTurn * (space ? 1.25 : 1);

    public Vector2 start_impulse(Vector2 velocity, Vector2 direction, double facing,
        double speed, bool space, bool stunned, bool boosting)
        => _driveTable.Kick(velocity, direction, facing, speed, space, stunned, boosting);
}
