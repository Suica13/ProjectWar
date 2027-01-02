using Godot;
using System;

namespace ProjectWar.Battle;

/// <summary>One sealed turn of movement. Contains managed numbers, value
/// vectors and immutable tuning only. A scene adapter supplies the rows after
/// ability callbacks, then replays contacts and feedback in roster order.</summary>
internal sealed class MotorFrame
{
    internal DriveRow[] Rows = [];
    private int _count;
    private double _dt;
    private float _step;
    private readonly ContactField _field;
    internal readonly Action Integrate;

    internal MotorFrame(ContactField field)
    {
        _field = field;
        Integrate = Execute;
    }

    internal void Begin(int count, double dt, float physicalStep)
    {
        if (Rows.Length < count) Array.Resize(ref Rows, Math.Max(count, Math.Max(32, Rows.Length * 2)));
        _count = count;
        _dt = dt;
        _step = physicalStep;
    }

    // Reference-free except for the immutable tuning table.
    internal DriveRow[] Inputs = [];
    internal void Reserve(int count, double dt, float step)
    {
        Begin(count, dt, step);
        if (Inputs.Length < count) Array.Resize(ref Inputs, Rows.Length);
    }

    private void Execute()
    {
        _field.Prepare();
        for (int n = 0; n < _count; ++n)
            if (Rows[n].Table != null) SolveDrive(ref Rows[n], _dt, _step);
    }

    [Flags]
    internal enum Input
    {
        Pressed = 1 << 0, Space = 1 << 1, Flying = 1 << 2, System = 1 << 3,
        Channeling = 1 << 4, Special = 1 << 5, Clash = 1 << 6, Guard = 1 << 7,
        Melee = 1 << 8, Scoped = 1 << 9, Transformed = 1 << 10, Evading = 1 << 11,
        DriveAxes = 1 << 12, Attacking = 1 << 13, Counter = 1 << 14
    }

    internal readonly record struct Strike(int Slot, int Stage, double Age, bool Boosting);

    internal sealed class DriveTable(float[] speeds, float[] turns,
        bool vehicle, bool allowed, bool launchFromRest, double flightBonus,
        double startCost, double capacity, bool hover, bool aircraft, bool ship,
        double inertia, double startupBonus, double consumption, double recovery, double overheatRecovery)
    {
        internal readonly float[] Speeds = (float[])speeds.Clone(), Turns = (float[])turns.Clone();
        internal readonly bool Vehicle = vehicle, Allowed = allowed, LaunchFromRest = launchFromRest;
        internal readonly double FlightBonus = flightBonus, StartCost = startCost;
        internal double Capacity => capacity;

        internal double Inertia(bool driving, bool space, bool flying, bool tackling)
        {
            double t = inertia;
            if (t < 0) t = hover && !space ? (driving ? 0.48 : 0.64) : (driving ? 0.24 : 0.32);
            if (tackling) t = 0.025;
            if (aircraft) t *= 1.5;
            else if (flying && !ship) t *= 1.25;
            if (space) t *= 2 * (aircraft ? 1.25 : ship ? 1.1 : 1);
            return Math.Max(0.025, t);
        }

        // Hold and release use exactly the same heat math as ignition, systems
        // and melee. Return whether the heat ceiling restarted the cooldown.
        internal bool UpdateHeat(double delta, ref double heat, ref bool boosting, ref bool exhausted,
            bool space, bool flying, bool tackling, bool evading, bool allowed, bool unlimited,
            double consumptionFactor, double recoveryFactor)
        {
            bool overheated = false;
            double rate = boosting ? consumption : -(exhausted ? overheatRecovery : recovery);
            if (rate > 0 && space) rate *= 0.75;
            rate *= rate > 0 ? consumptionFactor : recoveryFactor;
            if ((flying && !boosting) || tackling || evading) rate = 0;
            heat = Math.Clamp(heat + rate * delta, 0, capacity);
            if (capacity > 0 && heat >= capacity && !unlimited)
            {
                exhausted = true;
                boosting = false;
                overheated = true;
            }
            if (heat < 1e-6) heat = 0;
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
            if (!boosting || stunned || (hover && !space)) return velocity;
            Vector2 heading = direction.IsZeroApprox() ? Vector2.FromAngle((float)facing) : direction.Normalized();
            return velocity + heading * (float)Math.Max(0, speed + startupBonus - velocity.Dot(heading));
        }

    }

    internal record struct DriveRow
    {
        internal DriveTable Table;
        internal Vector2 Start, Initial, Move, Aim, Knockback, Evade, ChannelTarget;
        internal double Facing, RushDirection, Terrain, Elevation;
        internal Input Flags;
        internal Strike Attack;
        internal double RushSpeed;
        internal readonly bool Rushing => RushSpeed > 0;
        internal bool Stunned, Shielded, Burning, Deployed;
        internal bool Unlimited, FullBoost, Held, Pending, Boosting, Exhausted;
        internal double SpeedFactor, BoostBonus, Consumption, Recovery, Heat, Cooldown;

        internal Course Heading;
        internal bool Ignited, Guarding, Driving;
        internal double IgnitionHeat, Speed;
        internal Vector2 Target, Velocity, End;
    }

    internal static double Wrap(double angle) => angle - Math.Tau * Math.Floor((angle + Math.PI) / Math.Tau);
    internal static double Turn(double from, double to, double max) =>
        from + Math.Clamp(Wrap(to - from), -max, max);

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
            table.Capacity > 0 && table.Allowed && !row.Stunned && !locked)
        {
            row.Ignited = row.Boosting = row.Pending = true;
            double startCost = table.StartCost * (row.Burning ? 1.25 : 1.0);
            row.IgnitionHeat = row.Heat = Math.Min(table.Capacity,
                row.Heat + (row.FullBoost ? table.StartCost * consumption : startCost));
        }
        if (!pressed || row.Stunned || locked)
        {
            row.Boosting = false;
            if (previous) row.Cooldown = 0.1;
        }
        if ((row.Heat != 0 || row.Boosting || row.Exhausted) &&
            table.UpdateHeat(delta, ref row.Heat, ref row.Boosting, ref row.Exhausted, space, flying,
                row.Rushing, evading, table.Allowed, row.Unlimited, consumption, row.Recovery))
            row.Cooldown = 0.1;
        if (row.Rushing) row.Boosting = true;
        SolveDirection(ref row, delta, physicalStep);
    }

    internal static void SolveDirection(ref DriveRow row, double delta, float physicalStep)
    {
        var table = row.Table;
        Input flags = row.Flags;
        bool space = (flags & Input.Space) != 0;
        bool channel = (flags & Input.Channeling) != 0;
        bool melee = (flags & Input.Melee) != 0;
        bool drive = table.Vehicle && !row.Rushing && (flags & Input.DriveAxes) != 0;
        bool guard = (flags & (Input.Guard | Input.Attacking)) == Input.Guard && !row.Stunned;
        double turn = TurnRate(table.Turns[row.Boosting ? 1 : 0], space);
        var request = new Steering(row.Move, row.Aim, row.Facing, turn, row.Boosting);
        double forced = channel ? row.Start.AngleToPoint(row.ChannelTarget) : row.Rushing ? row.RushDirection : 0;
        row.Heading = Steer(request, delta, table.Vehicle, drive, row.Stunned,
            (flags & Input.Special) != 0, melee, row.Rushing, channel, forced);
        if (channel) row.Boosting = guard = false;
        row.Guarding = guard;
        int column = (row.Boosting ? 6 : 0) + (row.Shielded ? 3 : 0) + row.Heading.Bearing;
        double speed = table.Speeds[column] + (row.Boosting ? row.BoostBonus : 0);
        if (row.Boosting && (flags & Input.Flying) != 0) speed += table.FlightBonus;
        if ((flags & Input.Scoped) != 0) speed *= 0.75;
        if (guard && !row.Boosting) speed *= 0.65;
        if (row.Rushing) speed *= row.RushSpeed;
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

    internal static void SolveVelocity(ref DriveRow row, double delta, float physicalStep, double lunge)
    {
        var table = row.Table;
        bool flying = (row.Flags & Input.Flying) != 0;
        bool space = (row.Flags & Input.Space) != 0;
        var direction = row.Heading.Direction;
        if (row.Stunned) direction = row.Target = Vector2.Zero;
        row.Driving = direction.LengthSquared() > 0.001 || row.Boosting;
        double tau = table.Inertia(row.Driving, space, flying, row.Rushing);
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
            double thrust = table.Speeds[column] + row.BoostBonus + (flying ? table.FlightBonus : 0);
            velocity = row.Evade * (float)thrust * (float)row.Terrain * (float)row.SpeedFactor * (space ? 1.25f : 1f);
        }
        row.Velocity = row.Knockback.LengthSquared() > 1 ? row.Knockback : velocity;
        row.End = row.Start + row.Velocity * physicalStep;
    }
}
