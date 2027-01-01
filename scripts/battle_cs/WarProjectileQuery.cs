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
    private int[] _heads = [], _next = [];
    private WarUnitState[] _seats = [];
    private Node2D[] _actors = [];
    private Vector2[] _positions = [];
    private bool _publishedGrid;
    private int[] _pendingHits = [];
    private int _columns, _rows, _living;
    private double _cell;
    private byte[] _walls = [];
    private int _wallColumns, _wallRows;
    private double _wallCell;
    private GArray _candidates = null!;
    private Node2D? _resolver;
    private static readonly StringName ShieldRay = "shield_ray";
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
    private FriendlyCell[] _friendly = [];
    public void bind_output(GArray candidates) => _candidates = candidates;

    // Share the world's ordered grid. Do not marshal packed arrays or rebuild
    // a second actor list for every volley.
    public void prepare_grid(WarBattleGrid grid)
    {
        _actors = grid.Units;
        _positions = grid.PositionRows;
        _publishedGrid = true;
        if (_pendingHits.Length < _actors.Length) _pendingHits = new int[_actors.Length];
        _seats = grid.Seats;
        ++_generation;
        if (_contacts.Length != _actors.Length) _contacts = new Contact[_actors.Length];
        if (_friendly.Length != grid.Heads.Length) _friendly = new FriendlyCell[grid.Heads.Length];
        _heads = grid.Heads;
        _next = grid.Links;
        _cell = grid.Size;
        _columns = grid.Columns;
        _rows = _columns > 0 && _actors.Length == _next.Length ? _heads.Length / _columns : 0;
        _living = grid.Living;
    }

    private static int Cell(double pos, double size, int count) =>
        Math.Clamp((int)Math.Floor(pos / size), 0, count - 1);

    // A weapon hit may destroy a shield, eject its pilot, or move a target.
    // Keep a lazy view per physics tick. Direct hits evict only their contacts.
    private static readonly StringName HitRadius = "hit_radius_squared";
    private struct Contact
    {
        public long Seen, Inspected, Defense, Changed;
        public Vector2 Position;
        public int Team;
        public bool Shield;
        public double RadiusSquared;
        public long ShieldPose;
        public int FriendlySlot;
        public Transform2D Inverse;
        public Vector2 Half, Elevation;
    }
    private Contact[] _contacts = [];
    private long _generation;
    private readonly record struct Attack(Vector2 Origin, Vector2 Direction, int Team, double Range, Vector2 End, bool Direct);

    // A hull may be missed while an outstretched shield is hit. Never narrow
    // these rays until the live resolver has already evaluated that exact pose
    // for this volley. Hits discard the same contact as the script-side box.
    public void remember_shield(int index, Node2D unit, Transform2D inverse, Vector2 half, double elevation)
    {
        if ((uint)index >= _contacts.Length || _actors[index] != unit) return;
        ref Contact c = ref _contacts[index];
        if (c.Defense != _generation || !c.Shield) return;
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
        _publishedGrid = false;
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
        int slot = _contacts[index].FriendlySlot;
        if ((uint)slot < _friendly.Length) _friendly[slot].Generation = 0;
        _contacts[index] = new Contact { Changed = _generation };
    }

    // For plain hull hits the broad phase already computes the exact chord.
    // Keep its double precision distance and original ordering. The ordered
    // broad-phase API still defers any possible shield to its caller.
    public int body_row { get; private set; }
    public double body_distance { get; private set; }
    private int _candidateCount;
    private bool _shieldRequired;

    private bool Possible(int index, Vector2 midpoint, double squared, in Attack shot, out double distance, out bool shieldHit)
    {
        distance = double.PositiveInfinity;
        shieldHit = false;
        ref Contact c = ref _contacts[index];
        if (c.Inspected != _generation)
        {
            // Read the contiguous seat data before entering the scene tree.
            // A friendly formation needs neither transforms nor a hull radius.
            c.Team = _seats[index].team;
            c.Defense = 0;
            c.Inspected = _generation;
        }
        if (c.Team == shot.Team) return false;
        Node2D actor = _actors[index];
        if (c.Seen != _generation)
        {
            if (_publishedGrid && c.Changed != _generation) c.Position = _positions[index];
            else
            {
                if (!IsInstanceValid(actor)) return false;
                c.Position = actor.Position;
            }
            c.Seen = _generation;
        }
        if (midpoint.DistanceSquaredTo(c.Position) > squared) return false;
        if (c.Defense != _generation)
        {
            c.Shield = _seats[index].shield_hp > 0;
            c.RadiusSquared = actor.Get(HitRadius).AsDouble();
            c.Defense = _generation;
        }
        if (c.Shield && (c.ShieldPose != _generation || MayTouchShield(in c, in shot)))
        {
            if (!shot.Direct || _resolver == null)
            {
                _shieldRequired = true;
                return true;
            }
            if (_seats[index].exploded) return false;
            ++shield_tests;
            // The first test samples the live rig, including multiple shields.
            // remember_shield stores only unambiguous, stable single boxes.
            double fraction;
            if (c.ShieldPose == _generation)
                fraction = shield_fraction(c.Inverse, c.Half, c.Elevation, shot.Origin, shot.End);
            else
            {
                ++shield_samples;
                fraction = _resolver.Call(ShieldRay, actor, shot.Origin, shot.End, true).AsDouble();
            }
            if (fraction <= 1)
            {
                distance = shot.Range * fraction;
                shieldHit = true;
            }
        }
        var offset = shot.Origin - c.Position;
        double b = offset.Dot(shot.Direction);
        // The exact resolver uses the same float vector products followed by
        // double arithmetic. Treat tangents as possible, including rounding.
        double squaredDistance = offset.LengthSquared();
        double discriminant = b * b - squaredDistance + c.RadiusSquared;
        if (discriminant < -0.01) return shieldHit;
        if (discriminant < 0) return true;
        // Reject contacts on the infinite line that lie outside this tick's
        // segment. Mirror the resolver's float Dot / double subtraction order.
        var chord = Math.Sqrt(discriminant);
        double entry = Math.Max(0.0, -b - chord);
        bool inside = squaredDistance <= c.RadiusSquared;
        // Shield wins an exact tie with its own hull, and the first
        // actor wins ties across the ordered grid.
        if (entry < distance && entry <= shot.Range && (inside || -b + chord >= 0))
        {
            distance = entry;
            shieldHit = false;
        }
        return shieldHit || (-b - chord <= shot.Range + 0.0001 && (inside || -b + chord >= -0.0001));
    }

    public int probe_segment(Vector2 from, Vector2 to, Vector2 direction, double travel, int team) =>
        Probe(from, to, direction, travel, team, false);

    private int Probe(Vector2 from, Vector2 to, Vector2 direction, double travel, int team, bool plain)
    {
        if (_rows == 0 || _cell <= 0 || MayCrossWall(from, to)) return 0;
        body_row = -1;
        body_distance = double.PositiveInfinity;
        _candidateCount = 0;
        _shieldRequired = false;
        event_shield = false;
        bool found = Collect((from + to) * 0.5f, travel * 0.5 + 80, -1, _candidates,
            new Attack(from, direction, team, travel, to, plain));
        if (_shieldRequired) body_row = -1;
        if (!found) return 1;
        // No Godot array for a resolved hull or shield. Authored payloads
        // and standalone broad-phase probes retain the ordered candidate list.
        if (plain && body_row >= 0) return 3;
        _candidates.Clear();
        for (int i = 0; i < _candidateCount; ++i) _candidates.Add(_actors[_pendingHits[i]]);
        return 2;
    }

    // Preserve roster order for equal-distance contacts. A tether uses
    // the full candidate list since it can have a different collision radius.
    private struct Search(Vector2 point, double squared, int owner, GArray output, Attack? attack)
    {
        private Node2D? _ownerFirst;
        public bool HasContact { get; private set; }

        public void Visit(int index, WarProjectileQuery grid)
        {
            if (attack is { } shot)
            {
                if (!grid.Possible(index, point, squared, in shot, out var distance, out bool shieldHit)) return;
                if (!grid._shieldRequired && distance < grid.body_distance && !grid._seats[index].exploded)
                {
                    grid.body_row = grid._candidateCount;
                    grid.body_distance = distance;
                    grid.event_shield = shieldHit;
                }
                grid._pendingHits[grid._candidateCount++] = index;
                HasContact = true;
                return;
            }

            var unit = grid._actors[index];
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

    private bool AllFriendly(int cell, int first, int team)
    {
        ref FriendlyCell bucket = ref _friendly[cell];
        if (bucket.Generation == _generation) return bucket.Team == team;
        // No extra engine calls. Learn only from probes already needed for
        // the ordered resolver. A mixed cell can never be wholly friendly.
        int i = first;
        for (int left = _next.Length; left > 0 && (uint)i < _next.Length; left--)
        {
            ref Contact c = ref _contacts[i];
            if (c.Inspected != _generation) return false;
            c.FriendlySlot = cell;
            if (c.Team != team) return false;
            i = _next[i];
        }
        if (i >= 0) return false;
        bucket.Generation = _generation;
        bucket.Team = team;
        return true;
    }

    private bool Collect(Vector2 point, double radius, int owner, GArray output, Attack? attack = null)
    {
        if (owner < 0 && attack == null) output.Clear();
        if (_rows == 0 || _cell <= 0) return false;
        int x0 = Cell(point.X - radius, _cell, _columns), x1 = Cell(point.X + radius, _cell, _columns);
        int y0 = Cell(point.Y - radius, _cell, _rows), y1 = Cell(point.Y + radius, _cell, _rows);
        var search = new Search(point, radius * radius, owner, output, attack);
        if ((x1 - x0 + 1) * (y1 - y0 + 1) > _living)
        {
            for (int i = 0; i < _actors.Length; i++)
                search.Visit(i, this);
            return search.HasContact;
        }
        for (int x = x0; x <= x1; x++)
        for (int y = y0; y <= y1; y++)
        {
            int cell = y * _columns + x;
            int i = _heads[cell];
            if (i < 0) continue;
            if (attack is { } shot && _actors.Length >= 96 &&
                AllFriendly(cell, i, shot.Team)) continue;
            for (int left = _next.Length; left > 0 && (uint)i < _next.Length; left--)
            {
                search.Visit(i, this);
                i = _next[i];
            }
        }
        return search.HasContact;
    }

    public void nearby(GArray result, Vector2 point, double radius) => Collect(point, radius, -1, result);

    // Static walls can be destroyed, but never added without disabling this
    // shortcut. Stale occupied cells only cause a redundant physics ray.
    public void set_terrain(byte[] mask, int width, double scale)
    {
        _walls = mask;
        _wallColumns = width;
        _wallRows = width > 0 && mask.Length % width == 0 ? mask.Length / width : 0;
        _wallCell = scale;
    }

    // Certify clear sight only. A marked cell may contain a tiny polygon, a
    // demolished building or a friendly wall, all of which require the normal
    // physics query. The level's one-pixel conservative border covers edges.
    public bool clear_corridor(Vector2 from, Vector2 to)
    {
        if (_wallRows == 0 || _wallCell <= 0 || !from.IsFinite() || !to.IsFinite() ||
            from.X < 0 || to.X < 0 || from.Y < 0 || to.Y < 0 ||
            Math.Max(from.X, to.X) >= _wallColumns * _wallCell ||
            Math.Max(from.Y, to.Y) >= _wallRows * _wallCell) return false;
        int x = (int)(from.X / _wallCell), y = (int)(from.Y / _wallCell);
        int targetX = (int)(to.X / _wallCell), targetY = (int)(to.Y / _wallCell);
        int stepX = Math.Sign(targetX - x), stepY = Math.Sign(targetY - y);
        double dx = Math.Abs((double)to.X - from.X), dy = Math.Abs((double)to.Y - from.Y);
        // Compare crossing times by cross multiplication. Integer cells are
        // visited in increasing ray order, including both sides of a corner.
        double nextX = Math.Abs((stepX > 0 ? x + 1 : x) * _wallCell - from.X) * dy;
        double nextY = Math.Abs((stepY > 0 ? y + 1 : y) * _wallCell - from.Y) * dx;
        while (true)
        {
            if (_walls[y * _wallColumns + x] != 0) return false;
            if (x == targetX && y == targetY) return true;
            if (x != targetX && (y == targetY || nextX <= nextY))
            {
                if (nextX == nextY && y != targetY && _walls[(y + stepY) * _wallColumns + x] != 0) return false;
                x += stepX;
                nextX += _wallCell * dy;
            }
            else
            {
                y += stepY;
                nextY += _wallCell * dx;
            }
        }
    }

    private bool MayCrossWall(Vector2 from, Vector2 to)
    {
        if (_wallRows == 0 || _wallCell <= 0 || !from.IsFinite() || !to.IsFinite()) return true;
        int x0 = Cell(Math.Min(from.X, to.X), _wallCell, _wallColumns);
        int x1 = Cell(Math.Max(from.X, to.X), _wallCell, _wallColumns);
        int y0 = Cell(Math.Min(from.Y, to.Y), _wallCell, _wallRows);
        int y1 = Cell(Math.Max(from.Y, to.Y), _wallCell, _wallRows);
        if ((x1 - x0 + 1) * (y1 - y0 + 1) > 32) return !clear_corridor(from, to);
        for (int y = y0; y <= y1; y++)
        for (int x = x0; x <= x1; x++)
            if (_walls[y * _wallColumns + x] != 0) return true;
        return false;
    }

    public bool probe(GArray result, Vector2 from, Vector2 to, double travel)
    {
        nearby(result, (from + to) * 0.5f, travel * 0.5 + 80);
        return MayCrossWall(from, to);
    }

    // The caller owns the shot record. Only numerical inputs cross the
    // language boundary. Return 0 for the full resolver, 1 for open flight,
    // or 2 when the ordered candidates need an exact shield / body test.
    public int probe_flight(Vector2 from, Vector2 to, double travel, int ownerIndex)
    {
        if (_rows == 0 || _cell <= 0 || MayCrossWall(from, to)) return 0;
        body_row = -1;
        return Collect((from + to) * 0.5f, travel * 0.5 + 80, ownerIndex, _candidates) ? 2 : 1;
    }

    public void finish()
    {
        _rows = 0;
        _heads = _next = [];
    }
}
