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
    private Node2D[] _actors = [];
    private int _columns, _rows, _living;
    private double _cell;
    private byte[] _walls = [];
    private int _wallColumns, _wallRows;
    private double _wallCell;
    private GArray _candidates = null!;
    private Vector2[] _positions = [];

    // Within one ordered volley the grid's links are fixed. Once every unit
    // in a bucket is known to be friendly, skip that entire linked list.
    private struct FriendlyCell
    {
        public long Generation;
        public int Team;
    }
    private FriendlyCell[] _friendly = [];
    private bool _cacheTeams;
    public void cache_teams(bool enabled) => _cacheTeams = enabled;
    public void bind_output(GArray candidates) => _candidates = candidates;

    // Bound on roster changes, including swaps at constant population.
    // A Node reference does not own the node. Positions always come from
    // the live scene, and this instance belongs to one battle only.
    public void bind_actors(GArray actors)
    {
        _actors = new Node2D[actors.Count];
        for (int i = 0; i < _actors.Length; i++)
            _actors[i] = (Node2D)actors[i].AsGodotObject();
    }

    // Share the world's ordered grid. Do not marshal packed arrays or rebuild
    // a second actor list for every volley.
    public void prepare_grid(WarBattleGrid grid)
    {
        _actors = grid.Units;
        prepare(grid.Heads, grid.Links, grid.Columns, grid.Living, grid.Size);
    }

    public void prepare(int[] heads, int[] links, int columns, int living, double cell)
    {
        ++_generation;
        if (_contacts.Length != _actors.Length) _contacts = new Contact[_actors.Length];
        if (_cacheTeams && _friendly.Length != heads.Length) _friendly = new FriendlyCell[heads.Length];
        _heads = heads;
        _next = links;
        _cell = cell;
        _columns = columns;
        _rows = columns > 0 && _actors.Length == links.Length ? heads.Length / columns : 0;
        _living = living;
    }

    private static int Cell(double pos, double size, int count) =>
        Math.Clamp((int)Math.Floor(pos / size), 0, count - 1);

    // A weapon hit may destroy a shield, eject its pilot, or move a target.
    // Keep a lazy view per physics tick. Direct hits evict only their contacts.
    private static readonly StringName Team = "team", Shield = "shield_hp", HitRadius = "hit_radius_squared";
    private struct Contact
    {
        public long Seen, Inspected, Defense;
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
    private readonly record struct Attack(Vector2 Origin, Vector2 Direction, int Team, double Range, Vector2 End);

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
        c.RadiusSquared = unit.Get(HitRadius).AsDouble();
        c.ShieldPose = _generation;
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

    public void invalidate_volley() => ++_generation;

    public void invalidate_contact(int index, Node2D unit)
    {
        // Pilot swaps and roster changes need not preserve index == actor_id.
        if ((uint)index >= _contacts.Length || _actors[index] != unit)
        {
            invalidate_volley();
            return;
        }
        int slot = _contacts[index].FriendlySlot;
        if (_cacheTeams && (uint)slot < _friendly.Length) _friendly[slot].Generation = 0;
        _contacts[index] = default;
    }

    private bool Possible(int index, Vector2 midpoint, double squared, in Attack shot)
    {
        ref Contact c = ref _contacts[index];
        if (c.Inspected == _generation && c.Team == shot.Team) return false;
        Node2D actor = _actors[index];
        if (c.Seen != _generation)
        {
            if (!IsInstanceValid(actor)) return false;
            c.Position = actor.Position;
            c.Seen = _generation;
        }
        if (midpoint.DistanceSquaredTo(c.Position) > squared) return false;
        if (c.Inspected != _generation)
        {
            c.Team = actor.Get(Team).AsInt32();
            // Most flight segments are still inside friendly formation.
            // Resolve expensive defensive properties only for a hostile probe.
            c.Defense = 0;
            c.Inspected = _generation;
        }
        if (c.Team == shot.Team) return false;
        if (c.Defense != _generation)
        {
            c.Shield = actor.Get(Shield).AsDouble() > 0;
            if (!c.Shield) c.RadiusSquared = actor.Get(HitRadius).AsDouble();
            c.Defense = _generation;
        }
        if (c.Shield && (shot.Range < 0 || c.ShieldPose != _generation || MayTouchShield(in c, in shot)))
            return true;
        var offset = shot.Origin - c.Position;
        double b = offset.Dot(shot.Direction);
        // The exact resolver uses the same float vector products followed by
        // double arithmetic. Treat tangents as possible, including rounding.
        double squaredDistance = offset.LengthSquared();
        double discriminant = b * b - squaredDistance + c.RadiusSquared;
        if (discriminant < -0.01) return false;
        if (shot.Range < 0 || discriminant < 0) return true;
        // Reject contacts on the infinite line that lie outside this tick's
        // segment. Mirror the resolver's float Dot / double subtraction order.
        var chord = Math.Sqrt(discriminant);
        return -b - chord <= shot.Range + 0.0001 &&
               (squaredDistance <= c.RadiusSquared || -b + chord >= -0.0001);
    }

    public int probe_volley(Vector2 from, Vector2 to, Vector2 direction, double travel, int team)
    {
        if (_rows == 0 || _cell <= 0 || MayCrossWall(from, to)) return 0;
        return Collect((from + to) * 0.5f, travel * 0.5 + 80, -1, _candidates,
            new Attack(from, direction, team, -1, to)) ? 2 : 1;
    }

    public int probe_segment(Vector2 from, Vector2 to, Vector2 direction, double travel, int team)
    {
        if (_rows == 0 || _cell <= 0 || MayCrossWall(from, to)) return 0;
        return Collect((from + to) * 0.5f, travel * 0.5 + 80, -1, _candidates,
            new Attack(from, direction, team, travel, to)) ? 2 : 1;
    }

    // With an output buffer we need ALL live candidates, in grid order.
    // Without one we only need to prove an empty corridor. Use the snapshot
    // of this tick and stop looking at the first possible contact.
    private struct Search(Vector2 point, double squared, int owner, GArray? output, Attack? attack)
    {
        private Node2D? _ownerFirst;
        public bool HasContact { get; private set; }

        public bool Visit(int index, WarProjectileQuery grid)
        {
            if (output == null)
                return index != owner && point.DistanceSquaredTo(grid._positions[index]) <= squared;

            if (attack is { } shot)
            {
                if (!grid.Possible(index, point, squared, in shot)) return false;
                if (!HasContact) output.Clear();
                HasContact = true;
                output.Add(grid._actors[index]);
                return false;
            }

            var unit = grid._actors[index];
            if (!IsInstanceValid(unit) || point.DistanceSquaredTo(unit.Position) > squared) return false;
            if (!HasContact)
            {
                // A shooter alone is not a contact. Keep the old ordering if
                // additional candidates are found, without a managed Add/Clear
                // on every empty segment.
                if (index == owner)
                {
                    _ownerFirst = unit;
                    return false;
                }
                if (owner >= 0) output.Clear();
                if (_ownerFirst != null) output.Add(_ownerFirst);
                HasContact = true;
            }
            output.Add(unit);
            return false;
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

    private bool Collect(Vector2 point, double radius, int owner, GArray? output, Attack? attack = null)
    {
        if (owner < 0 && attack == null) output?.Clear();
        if (_rows == 0 || _cell <= 0) return false;
        int x0 = Cell(point.X - radius, _cell, _columns), x1 = Cell(point.X + radius, _cell, _columns);
        int y0 = Cell(point.Y - radius, _cell, _rows), y1 = Cell(point.Y + radius, _cell, _rows);
        var search = new Search(point, radius * radius, owner, output, attack);
        if ((x1 - x0 + 1) * (y1 - y0 + 1) > _living)
        {
            for (int i = 0; i < _actors.Length; i++)
                if (search.Visit(i, this)) return true;
            return search.HasContact;
        }
        for (int x = x0; x <= x1; x++)
        for (int y = y0; y <= y1; y++)
        {
            int cell = y * _columns + x;
            int i = _heads[cell];
            if (i < 0) continue;
            if (_cacheTeams && attack is { } shot && _actors.Length >= 96 &&
                AllFriendly(cell, i, shot.Team)) continue;
            for (int left = _next.Length; left > 0 && (uint)i < _next.Length; left--)
            {
                if (search.Visit(i, this)) return true;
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
        return Collect((from + to) * 0.5f, travel * 0.5 + 80, ownerIndex, _candidates) ? 2 : 1;
    }

    // Certify only empty corridors for this tick. A hit invalidates the
    // certificates, and ambiguous segments always use live ordered queries.
    public byte[] open_flights(Vector4[] segments, double[] distances, int[] owners)
    {
        byte[] clear = new byte[segments.Length];
        if (_rows == 0 || _cell <= 0 || segments.Length != distances.Length ||
            segments.Length != owners.Length) return clear;
        if (_positions.Length != _actors.Length) _positions = new Vector2[_actors.Length];
        for (int i = 0; i < _actors.Length; i++)
        {
            if (!IsInstanceValid(_actors[i])) return clear;
            _positions[i] = _actors[i].Position;
        }
        for (int i = 0; i < segments.Length; i++)
        {
            if (distances[i] <= 0) continue;
            ref readonly var path = ref segments[i];
            Vector2 origin = new(path.X, path.Y);
            Vector2 end = origin + new Vector2(path.Z, path.W) * (float)distances[i];
            if (!MayCrossWall(origin, end) &&
                !Collect((origin + end) * 0.5f, distances[i] * 0.5 + 80, owners[i], null)) clear[i] = 1;
        }
        return clear;
    }

    public void finish()
    {
        _rows = 0;
        _heads = _next = [];
    }
}
