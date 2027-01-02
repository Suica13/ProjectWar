using Godot;
using System;

namespace ProjectWar.Battle;

public partial class WarProjectileQuery
{
    private enum Curve : byte { Round, Grenade, Mortar, Bomb }
    private struct Route
    {
        internal Vector2 Origin, Direction, Destination;
        internal double Speed, Age, Life, Remaining, Elevation, Initial, Duration, Gravity;
        internal double Turn, Tracking, RadiusScale;
        internal int Team;
        internal Curve Type;
        internal bool Space, Wire, Guided, Lost;
    }
    private readonly record struct Sample(double Age, double Life, Vector2 Position, Vector2 Direction,
        double Elevation, double Remaining, double Travel, bool Lost);

    private sealed partial class FlightFrame
    {
        internal Route[] Routes = [];
        internal Sample[] Samples = [];
        internal Plan[] Impacts = [];
        internal int[] Slots = [];
        internal int Size;
        internal static double MortarHeight(double start, double duration, double gravity, double time, bool space) =>
            space ? start : (duration - time) * (start / duration + 0.5 * gravity * time);

        // Pure input rows also cover mortar interception, thrown items,
        // timed fuses, powered and wire-guided flight, and mirrored shots.
        internal Sample Move(in Route input, double dt)
        {
            double age = input.Age + dt, life = input.Life - dt;
            Vector2 start = input.Origin, dir = input.Direction, target = input.Destination;
            double z = input.Elevation, remaining = input.Remaining;
            double travel = 0;
            Vector2 end;
            switch (input.Type)
            {
                case Curve.Mortar:
                {
                    double t = life <= 0 ? input.Duration : Math.Clamp(age, 0, input.Duration);
                    end = t >= input.Duration ? target : start.Lerp(target, (float)(t / input.Duration));
                    z = MortarHeight(input.Initial, input.Duration, input.Gravity, t, input.Space);
                    double rise = input.Space ? 0 : input.Gravity * (input.Duration * 0.5 - t) - input.Initial / input.Duration;
                    var tangent = (target - start) / (float)input.Duration + Vector2.Up * (float)rise;
                    if (!tangent.IsZeroApprox()) dir = tangent.Normalized();
                    remaining = Math.Max(0, life) * input.Speed;
                    break;
                }
                case Curve.Grenade:
                case Curve.Bomb:
                    end = start.Lerp(target, (float)Math.Clamp(age / input.Duration, 0, 1));
                    if (input.Type == Curve.Bomb) z = Math.Max(0, input.Initial - 0.5 * input.Gravity * age * age);
                    else if (!input.Space) z = Mathf.Lerp(input.Initial, Height(target), Math.Clamp(age / Math.Max(input.Duration, 0.01), 0, 1));
                    break;
                default:
                    if (input.Guided && (input.Wire
                        ? input.Age < input.Tracking && (target - start).Dot(dir) > 0
                        : age < input.Tracking))
                    {
                        // Only steer for the portion of this tick before guidance expires.
                        double steerTime = Math.Min(dt, input.Tracking - input.Age);
                        double toward = input.Wire ? start.AngleToPoint(target) : start.DirectionTo(target).Angle();
                        dir = Vector2.FromAngle((float)Mathf.RotateToward(dir.Angle(), toward, input.Turn * steerTime));
                    }
                    travel = Math.Min(input.Remaining, input.Speed * dt);
                    end = start + dir * (float)travel;
                    remaining -= travel;
                    break;
            }
            return new Sample(age, life, end, dir, z, remaining, travel, input.Lost);
        }

        // Terrain and I-fields can shorten this segment on the main thread.
        // Candidate order and chord distances do not depend on that cutoff.
        internal void MovePath(int index)
        {
            ref readonly var r = ref Routes[index];
            Samples[index] = Move(in r, Delta);
            if (r.Type != Curve.Round || r.RadiusScale < 0) return;
            SweepPath(index, r.Team);
        }

        internal void SweepPath(int index, int team)
        {
            ref readonly var motion = ref Samples[index];
            ref readonly var r = ref Routes[index];
            ref var plan = ref Impacts[index];
            plan = new Plan { Team = team, End = motion.Position, Travel = motion.Travel, Revision = Revision };
            Trace(ref plan, r.Origin, motion.Direction, true, r.RadiusScale);
        }

        internal void Resize(int length)
        {
            if (length <= Routes.Length) return;
            int capacity = Math.Max(length, Math.Max(16, Routes.Length * 2));
            Routes = new Route[capacity];
            Samples = new Sample[capacity];
            Impacts = new Plan[capacity];
            Slots = new int[capacity];
        }
    }

    private readonly double[] _sample = new double[10];
    private long _authorRevision, _publishedRevision;
    public bool guidance_changed => _publishedRevision != _authorRevision;

    // Skip native resident slots without reading the GDScript roster.
    public int begin_paths(int count, bool staged)
    {
        _frame.Size = 0;
        _publishedRevision = _authorRevision;
        _frame.Resize(count);
        return next_path(0, count, staged);
    }

    public int next_path(int index, int count, bool staged)
    {
        if (staged)
            while (index < count && _order[index] >= 0) ++index;
        return index;
    }

    public void queue_ground(int index, Vector2 start, Vector2 direction, Vector2 end,
        double speed, double age, double life, double remaining, double height, double initial,
        double duration, double gravity, bool space, bool mortar, bool bomb)
    {
        _frame.Slots[_frame.Size++] = index;
        _frame.Routes[index] = Ground(start, direction, end, speed, age, life, remaining,
            height, initial, duration, gravity, space, mortar, bomb);
    }

    private static Route Ground(Vector2 start, Vector2 direction, Vector2 end,
        double speed, double age, double life, double remaining, double height, double initial,
        double duration, double gravity, bool space, bool mortar, bool bomb) => new()
    {
        Type = mortar ? Curve.Mortar : bomb ? Curve.Bomb : Curve.Grenade,
        Origin = start, Direction = direction, Destination = end,
        Speed = speed, Age = age, Life = life, Remaining = remaining, Elevation = height, Initial = initial,
        Duration = duration, Gravity = gravity, Space = space
    };

    // Used by launch and snapshot restore before the first simulation step.
    public double[] mortar_pose(Vector2 start, Vector2 direction, Vector2 end, double speed,
        double age, double life, double initial, double duration, double gravity, bool space)
    {
        var route = Ground(start, direction, end, speed, age, life, 0, 0, initial, duration, gravity, space, true, false);
        FillSample(_frame.Move(in route, 0), _sample);
        return _sample;
    }

    public double mortar_height(double initial, double duration, double gravity, double elapsed, bool space) =>
        FlightFrame.MortarHeight(initial, duration, gravity, elapsed, space);

    public double altitude(Vector2 position, double elevation, double initial, double descent, double age, double dt, bool space) =>
        _frame.Altitude(position, elevation, initial, descent, age, dt, space);

    public void queue_path(int index, Vector2 start, Vector2 direction, Vector2 target,
        double speed, double age, double life, double remaining, double tracking, double turn, bool wire,
        bool lost, bool immediate, int team, double radiusScale)
    {
        ref Route route = ref _frame.Routes[index];
        route = new Route
        {
            Origin = start, Direction = direction, Destination = target,
            Speed = speed, Age = age, Life = life, Remaining = remaining,
            Tracking = tracking, Turn = turn, Wire = wire, Guided = target.IsFinite(), Lost = lost,
            Team = team, RadiusScale = radiusScale
        };
        if (immediate)
        {
            RefreshContacts();
            _frame.Scratch();
            _frame.MovePath(index);
        }
        else _frame.Slots[_frame.Size++] = index;
    }

    private static void FillSample(in Sample result, Span<double> output)
    {
        output[0] = result.Age;
        output[1] = result.Life;
        output[2] = result.Position.X;
        output[3] = result.Position.Y;
        output[4] = result.Direction.X;
        output[5] = result.Direction.Y;
        output[6] = result.Elevation;
        output[7] = result.Remaining;
        output[8] = result.Travel;
        output[9] = result.Lost ? 1 : 0;
    }

    public double descent_time(double range, double speed) => Math.Clamp(range / Math.Max(1, speed), 0.2, 1);

    public bool close_combat(Vector2 delta, Vector2 direction, double range, double unrestricted, bool shock)
    {
        double distance = delta.Length();
        return distance <= range && (shock || distance <= unrestricted || direction.Dot(delta.Normalized()) >= Math.Cos(1.2));
    }

    public bool flame_overlap(Vector2 offset, double bearing, double halfAngle, double radius) =>
        Math.Abs(Mathf.Wrap(offset.Angle() - bearing, -Math.PI, Math.PI)) <= halfAngle + Math.Atan2(radius, Math.Max(1, offset.Length()));

    public int flame_pulses(double age, double duration, int pulses) =>
        Math.Min(pulses, (int)Math.Ceiling(age / (duration / pulses)));
}
