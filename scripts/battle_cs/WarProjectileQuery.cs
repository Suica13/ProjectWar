using Godot;
using System;
using GArray = Godot.Collections.Array;

namespace ProjectWar.Battle;

/// <summary>
/// Broad phase for the existing unit grid. Keep bucket order and read current
/// transforms so consecutive hits in the same tick see the same world as the resolver.
/// </summary>
public partial class WarProjectileQuery : RefCounted
{
    private readonly FlightFrame _frame = new();
    private Action? _traceBatch;
    private BattleThread? _worker;
    private WarUnitState[] _seats = [];
    private Node2D[] _actors = [];
    private int[] _pendingHits = [], _invalid = [];
    private int _invalidCount;
    private bool _reload, _prepared;
    private GArray _candidates = null!;
    private Node2D? _resolver;
    private static readonly StringName ShieldRay = "shield_ray", Eligible = "eligible_contact";
    public bool event_shield { get; private set; }
    public long shield_tests { get; private set; }
    public long shield_samples { get; private set; }
    public long shield_events { get; private set; }
    public void bind_shields(Node2D resolver) => _resolver = resolver;

    // Within one ordered volley the grid's links are fixed. Once every unit
    // in a bucket is known to be friendly, skip that entire linked list.
    private struct FriendlyCell
    {
        public long Generation;
        public int Team;
    }
    public void bind_output(GArray candidates) => _candidates = candidates;
    public void bind_worker(WarBattleGrid grid) => _worker = grid.Worker;
    public long planned_segments { get; private set; }
    public long retraced_segments { get; private set; }

    public void prepare_grid(WarBattleGrid grid)
    {
        _worker = grid.Worker;
        _prepared = _reload = false;
        _invalidCount = 0;
        _actors = grid.Units;
        _seats = grid.Seats;
        int count = _actors.Length;
        if (_pendingHits.Length < count)
        {
            _pendingHits = new int[count];
            _invalid = new int[count];
        }
        ++_generation;
        ++_frame.Revision;
        if (_contacts.Length != count) _contacts = new Contact[count];
        if (_frame.Hulls.Length != count) _frame.Hulls = new Hull[count];
        _frame.Heads = grid.Heads;
        _frame.Links = grid.Links;
        _frame.CellSize = grid.Size;
        _frame.Columns = grid.Columns;
        _frame.Rows = grid.Columns > 0 && count == grid.Links.Length ? grid.Heads.Length / grid.Columns : 0;
        _frame.Living = grid.Living;
        if (_frame.Rows == 0) return;
        var positions = grid.PositionRows;
        for (int i = 0; i < count; ++i)
            _frame.Hulls[i] = Capture(i, positions[i]);
    }

    private Hull Capture(int index, Vector2 position)
    {
        var seat = _seats[index];
        return new Hull(position, seat.hit_radius_squared, seat.team, seat.shield_hp > 0, seat.exploded);
    }

    private void RefreshContacts()
    {
        if (_reload)
        {
            ++_frame.Revision;
            for (int i = 0; i < _actors.Length; ++i) Refresh(i);
        }
        else
            for (int i = 0; i < _invalidCount; ++i) Refresh(_invalid[i]);
        _reload = false;
        _invalidCount = 0;
    }

    private void Refresh(int index)
    {
        ref Hull previous = ref _frame.Hulls[index];
        var actor = _actors[index];
        var next = IsInstanceValid(actor) ? Capture(index, actor.Position) :
            new Hull(Vector2.Inf, 0, -1, false, true);
        if (previous != next) ++_frame.Revision;
        previous = next;
        _contacts[index] = default;
    }

    private static int Cell(double pos, double size, int count) =>
        Math.Clamp((int)Math.Floor(pos / size), 0, count - 1);

    // The adapter caches only sampled rig poses. Hull data is a plain snapshot.
    private struct Contact
    {
        public long ShieldPose;
        public bool Invalid;
        public Transform2D Inverse;
        public Vector2 Half, Elevation;
    }
    private Contact[] _contacts = [];
    private long _generation;
    private readonly record struct Attack(Vector2 Origin, Vector2 End);

    // A hull may be missed while an outstretched shield is hit. Never narrow
    // these rays until the live resolver has already evaluated that exact pose
    // for this volley. Hits discard the same contact as the script-side box.
    public void remember_shield(int index, Node2D unit, Transform2D inverse, Vector2 half, double elevation)
    {
        if ((uint)index >= _contacts.Length || _actors[index] != unit) return;
        ref Contact c = ref _contacts[index];
        if (!_frame.Hulls[index].Shield || c.Invalid) return;
        c.Inverse = inverse;
        c.Half = half;
        c.Elevation = new Vector2(0, (float)elevation);
        c.ShieldPose = _generation;
    }

    // Same segment-vs-oriented-box calculation for ordinary rounds and
    // authored contact queries. Both endpoints are transformed before the
    // subtraction, using float vectors and double division as in the scene.
    public double shield_fraction(Transform2D inverse, Vector2 half, Vector2 height, Vector2 start, Vector2 end)
    {
        Vector2 a = inverse * (start - height);
        Vector2 d = inverse * (end - height) - a;
        double lo = 0, hi = 1;
        for (int axis = 0; axis < 2; ++axis)
        {
            double origin = a[axis], delta = d[axis], r = half[axis];
            if (Math.Abs(delta) < 0.00001)
            {
                if (Math.Abs(origin) > r) return double.PositiveInfinity;
                continue;
            }
            double enter = (-r - origin) / delta, leave = (r - origin) / delta;
            lo = Math.Max(lo, Math.Min(enter, leave));
            hi = Math.Min(hi, Math.Max(enter, leave));
            if (lo > hi) return double.PositiveInfinity;
        }
        return lo;
    }

    private static bool MayTouchShield(in Contact c, in Attack shot)
    {
        // Transform both endpoints in the same order as shield_ray. Only
        // reject when BOTH endpoints are outside a common separating plane.
        // Leave corners, touches and all ambiguous cases to the exact slabs.
        var a = c.Inverse * (shot.Origin - c.Elevation);
        var b = c.Inverse * (shot.End - c.Elevation);
        var extent = c.Half + new Vector2(0.01f, 0.01f);
        return !((a.X < -extent.X && b.X < -extent.X) ||
                 (a.X >  extent.X && b.X >  extent.X) ||
                 (a.Y < -extent.Y && b.Y < -extent.Y) ||
                 (a.Y >  extent.Y && b.Y >  extent.Y));
    }

    public void invalidate_volley()
    {
        ++_generation;
        _reload = true;
    }

    public void invalidate_pair(int targetIndex, Node2D target, int ownerIndex, Node2D owner)
    {
        invalidate_contact(targetIndex, target);
        invalidate_contact(ownerIndex, owner);
    }

    public void invalidate_contact(int index, Node2D unit)
    {
        // Pilot swaps and roster changes need not preserve index == actor_id.
        if ((uint)index >= _contacts.Length || _actors[index] != unit)
        {
            invalidate_volley();
            return;
        }
        if (_contacts[index].Invalid || _reload) return;
        _invalid[_invalidCount++] = index;
        _contacts[index] = new Contact { Invalid = true };
    }

    // For plain hull hits the broad phase already computes the exact chord.
    // Keep its double precision distance and original ordering. The ordered
    // broad-phase API still defers any possible shield to its caller.
    public int body_row { get; private set; }
    public double body_distance { get; private set; }
    private int _candidateCount;
    private bool _shieldRequired;

    public int probe_segment(Vector2 from, Vector2 to, Vector2 direction, double travel, int team)
    {
        RefreshContacts();
        _frame.Scratch();
        Plan plan = new() { End = to, Travel = travel, Team = team };
        _frame.Trace(ref plan, from, direction);
        return Resolve(in plan, from, false);
    }

    // Reduce strictly in spatial index order. The first shield can still require
    // sampling an animated sprite, so that request is made at commit, not while
    // predicting several shots ahead of mutations in this tick.
    private int Resolve(in Plan plan, Vector2 from, bool direct, bool scene = false,
        double limit = double.PositiveInfinity, RefCounted? eligibility = null)
    {
        if (!scene && (plan.Blocked || (_deviceCount != 0 && NearDevice(from, plan.End)))) return 0;
        body_row = -1;
        body_distance = limit;
        _candidateCount = 0;
        _shieldRequired = false;
        event_shield = false;
        if (plan.Count == 0) return 1;
        var shot = new Attack(from, plan.End);
        for (int i = plan.First; i < plan.First + plan.Count; ++i)
        {
            ref readonly Candidate candidate = ref _frame.Candidates[i];
            int index = candidate.Index;
            ref readonly Hull hull = ref _frame.Hulls[index];
            if (scene && (hull.Dead || (eligibility != null && !eligibility.Call(Eligible, _actors[index]).AsBool()))) continue;
            ref Contact c = ref _contacts[index];
            double distance = candidate.Distance;
            bool shieldHit = false, possible = candidate.Possible;
            if (hull.Shield && (c.ShieldPose != _generation || MayTouchShield(in c, in shot)))
            {
                if (!direct || _resolver == null)
                {
                    possible = _shieldRequired = true;
                }
                else
                {
                    if (hull.Dead) continue;
                    ++shield_tests;
                    double fraction;
                    if (c.ShieldPose == _generation)
                        fraction = shield_fraction(c.Inverse, c.Half, c.Elevation, from, plan.End);
                    else
                    {
                        ++shield_samples;
                        fraction = _resolver.Call(ShieldRay, _actors[index], from, plan.End, true).AsDouble();
                    }
                    if (fraction <= 1 && plan.Travel * fraction <= distance)
                    {
                        shieldHit = true;
                        distance = plan.Travel * fraction;
                    }
                }
            }
            if (!possible && !shieldHit) continue;
            if (!_shieldRequired && !hull.Dead && distance < body_distance)
            {
                body_row = _candidateCount;
                body_distance = distance;
                event_shield = shieldHit;
            }
            _pendingHits[_candidateCount++] = index;
        }
        if (_shieldRequired) body_row = -1;
        if (_candidateCount == 0) return 1;
        if (direct && body_row >= 0) return 3;
        if (scene) return 1;
        _candidates.Clear();
        for (int i = 0; i < _candidateCount; ++i) _candidates.Add(_actors[_pendingHits[i]]);
        return 2;
    }

    // Preserve roster order for equal-distance contacts. A tether uses
    // the full candidate list since it can have a different collision radius.
    private struct Search(Vector2 point, double squared, int owner, GArray output, Node2D[] actors) : FlightFrame.IVisitor
    {
        private Node2D? _ownerFirst;
        public bool HasContact { get; private set; }

        public void Visit(int index, FlightFrame frame)
        {
            var unit = actors[index];
            if (!IsInstanceValid(unit) || point.DistanceSquaredTo(unit.Position) > squared) return;
            if (!HasContact)
            {
                // A shooter alone is not a contact. Keep the old ordering if
                // additional candidates are found, without a managed Add/Clear
                // on every empty segment.
                if (index == owner)
                {
                    _ownerFirst = unit;
                    return;
                }
                if (owner >= 0) output.Clear();
                if (_ownerFirst != null) output.Add(_ownerFirst);
                HasContact = true;
            }
            output.Add(unit);
            return;
        }
    }

    private bool Collect(Vector2 point, double radius, int owner, GArray output)
    {
        if (owner < 0) output.Clear();
        var search = new Search(point, radius * radius, owner, output, _actors);
        _frame.Walk(ref search, point, radius, false, 0);
        return search.HasContact;
    }

    public void nearby(GArray result, Vector2 point, double radius) => Collect(point, radius, -1, result);
    public void set_terrain(byte[] mask, int width, double scale) => _frame.set_terrain(mask, width, scale);
    public bool mark_obstacle(Rect2I cells) => _frame.mark_obstacle(cells);
    public bool clear_corridor(Vector2 from, Vector2 to) => _frame.clear_corridor(from, to);

    // A carried device may be dropped by an earlier hit. Keep live positions
    // and leave ownership, removal and hit order to strategic_support.ray.
    private Node2D[] _devices = [];
    private int _deviceCount;
    private float _deviceReach;

    public void watch_devices(GArray devices, float radius)
    {
        _deviceCount = devices.Count;
        if (_devices.Length < _deviceCount) Array.Resize(ref _devices, _deviceCount);
        for (int i = 0; i < _deviceCount; ++i) _devices[i] = devices[i].As<Node2D>();
        _deviceReach = radius + 1f;
    }

    private bool NeedsSceneRay(Vector2 from, Vector2 to) =>
        _frame.Rows == 0 || _frame.CellSize <= 0 || _frame.MayCrossWall(from, to) ||
        (_deviceCount != 0 && NearDevice(from, to));

    private bool NearDevice(Vector2 from, Vector2 to)
    {
        var min = from.Min(to) - new Vector2(_deviceReach, _deviceReach);
        var max = from.Max(to) + new Vector2(_deviceReach, _deviceReach);
        for (int i = 0; i < _deviceCount; ++i)
        {
            var device = _devices[i];
            if (!IsInstanceValid(device)) continue;
            var p = device.Position;
            if (p.X >= min.X && p.X <= max.X && p.Y >= min.Y && p.Y <= max.Y) return true;
        }
        return false;
    }

    public bool probe(GArray result, Vector2 from, Vector2 to, double travel)
    {
        nearby(result, (from + to) * 0.5f, travel * 0.5 + 80);
        return _frame.MayCrossWall(from, to);
    }

    // The caller owns the shot record. Only numerical inputs cross the
    // language boundary. Return 0 for the full resolver, 1 for open flight,
    // or 2 when the ordered candidates need an exact shield / body test.
    public int probe_flight(Vector2 from, Vector2 to, double travel, int ownerIndex)
    {
        if (NeedsSceneRay(from, to)) return 0;
        body_row = -1;
        return Collect((from + to) * 0.5f, travel * 0.5 + 80, ownerIndex, _candidates) ? 2 : 1;
    }

    public void finish()
    {
        _frame.Rows = 0;
        _prepared = false;
        if (_deviceCount > 0)
        {
            Array.Clear(_devices, 0, _deviceCount);
            _deviceCount = 0;
        }
        _frame.Heads = _frame.Links = [];
    }
}
