using Godot;
using System;

namespace ProjectWar.Battle;

public partial class WarProjectileQuery
{
    private const int TravelOnly = 1, BodyContact = 3, EndOfRange = 4, WallContact = 5, DeviceContact = 6;
    private static readonly StringName ObstacleRay = "_flight_obstacle", BarrierRay = "_flight_barrier", DeviceRay = "ray";
    public GodotObject? event_obstacle { get; private set; }
    private readonly double[] _committed = new double[16];

    // Called only on the scene thread. Exact rays run only for cells not
    // certified clear. The same reduction handles pool slots and authored
    // trajectories, including a hull immediately in front of a structure.
    private int ContactAt(in Plan plan, WarUnitState shooter, Vector2 start, Vector2 direction,
        bool terrain, RefCounted? eligibility = null, RefCounted? barrier = null, GodotObject? devices = null)
    {
        event_obstacle = null;
        event_victim = null;
        double best = plan.Travel + 1;
        int kind = TravelOnly;
        if (terrain)
        {
            using var hit = _resolver!.Call(ObstacleRay, shooter.Body, start, plan.End).AsGodotDictionary();
            if (hit.Count != 0)
            {
                best = start.DistanceTo(hit["position"].AsVector2());
                event_obstacle = hit["collider"].AsGodotObject();
                kind = WallContact;
            }
        }
        if (barrier != null)
        {
            using var hit = _resolver!.Call(BarrierRay, barrier, direction, plan.Travel, best).AsGodotArray();
            if (hit.Count != 0)
            {
                event_victim = hit[0].As<Node2D>();
                best = hit[1].AsDouble();
                kind = BodyContact;
            }
        }
        Resolve(in plan, start, true, true, best, eligibility);
        if (body_row >= 0)
        {
            event_victim = _actors[_pendingHits[body_row]];
            kind = BodyContact;
        }
        if (devices != null)
        {
            using var hit = devices.Call(DeviceRay, start, direction, Math.Min(body_distance, plan.Travel + 0.001)).AsGodotArray();
            if (hit[0].AsGodotObject() is { } device)
            {
                event_victim = null;
                event_obstacle = device;
                event_shield = false;
                body_distance = hit[1].AsDouble();
                kind = DeviceContact;
            }
        }
        if (kind == BodyContact) event_obstacle = null;
        return kind;
    }

    // Derive the event endpoint and post-impact survivor together. The
    // network owner's hit report consumes pre-penetration position and range,
    // so the adapter publishes that first and commits the suffix afterwards.
    private static void CommitSegment(FlightFrame frame, in Sample move, Vector2 origin, int kind, double best,
        bool shield, int ordinal, int penetration, bool melee, double elevation, double initial,
        double descent, bool space, Span<double> output)
    {
        Vector2 position = origin + move.Direction * (float)Math.Min(best, move.Travel);
        Vector2 survivor = position;
        double left = move.Remaining;
        bool pierced = kind == BodyContact && !shield;
        if (pierced && ordinal + 1 < Math.Max(1, penetration))
        {
            survivor += move.Direction * 0.1f;
            left += Math.Max(0, move.Travel - best);
        }
        else if (kind != TravelOnly) left = 0;
        bool retire = left <= 0 || move.Life <= 0;
        if (retire && !melee && kind == TravelOnly) kind = EndOfRange;
        output[2] = position.X;
        output[3] = position.Y;
        output[6] = frame.Altitude(position, elevation, initial, descent, move.Age, frame.Delta, space);
        output[10] = kind;
        output[11] = survivor.X;
        output[12] = survivor.Y;
        output[13] = left;
        output[14] = retire ? 1 : 0;
        output[15] = pierced ? 1 : 0;
    }

    public double[] commit_path(int index, WarUnitState shooter, bool simulate, bool probe, RefCounted? eligibility,
        RefCounted? barrier, GodotObject? devices, int ordinal, int penetration, bool melee,
        double elevation, double initial, double descent, bool space)
    {
        ref readonly var r = ref _frame.Routes[index];
        ref readonly var motion = ref _frame.Samples[index];
        FillSample(in motion, _committed);
        if (r.Type != Curve.Round)
        {
            _committed[10] = motion.Life <= 0 ? EndOfRange : TravelOnly;
            return _committed;
        }
        int kind = TravelOnly;
        double best = motion.Travel;
        if (simulate && r.RadiusScale >= 0)
        {
            RefreshContacts();
            ref var plan = ref _frame.Impacts[index];
            if (shooter.team != plan.Team || plan.Revision != _frame.Revision)
            {
                _frame.Scratch();
                _frame.SweepPath(index, shooter.team);
            }
            kind = ContactAt(in plan, shooter, r.Origin, motion.Direction, plan.Blocked || !probe, eligibility, barrier, devices);
            best = body_distance;
        }
        else
        {
            event_victim = null;
            event_obstacle = null;
            event_shield = false;
        }
        CommitSegment(_frame, in motion, r.Origin, kind, best, event_shield, ordinal, penetration, melee, elevation, initial,
            descent, space, _committed);
        return _committed;
    }
}
