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

    public void prepare(int[] heads, int[] links, int columns, int living, double cell)
    {
        _heads = heads;
        _next = links;
        _cell = cell;
        _columns = columns;
        _rows = columns > 0 && _actors.Length == links.Length ? heads.Length / columns : 0;
        _living = living;
    }

    private static int Cell(double pos, double size, int count) =>
        Math.Clamp((int)Math.Floor(pos / size), 0, count - 1);

    // With an output buffer we need ALL live candidates, in grid order.
    // Without one we only need to prove an empty corridor. Use the snapshot
    // of this tick and stop looking at the first possible contact.
    private struct Search(Vector2 point, double squared, int owner, GArray? output)
    {
        private Node2D? _ownerFirst;
        public bool HasContact { get; private set; }

        public bool Visit(int index, WarProjectileQuery grid)
        {
            if (output == null)
                return index != owner && point.DistanceSquaredTo(grid._positions[index]) <= squared;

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

    private bool Collect(Vector2 point, double radius, int owner, GArray? output)
    {
        if (owner < 0) output?.Clear();
        if (_rows == 0 || _cell <= 0) return false;
        int x0 = Cell(point.X - radius, _cell, _columns), x1 = Cell(point.X + radius, _cell, _columns);
        int y0 = Cell(point.Y - radius, _cell, _rows), y1 = Cell(point.Y + radius, _cell, _rows);
        var search = new Search(point, radius * radius, owner, output);
        if ((x1 - x0 + 1) * (y1 - y0 + 1) > _living)
        {
            for (int i = 0; i < _actors.Length; i++)
                if (search.Visit(i, this)) return true;
            return search.HasContact;
        }
        for (int x = x0; x <= x1; x++)
        for (int y = y0; y <= y1; y++)
        {
            int i = _heads[y * _columns + x];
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

    private bool MayCrossWall(Vector2 from, Vector2 to)
    {
        if (_wallRows == 0 || _wallCell <= 0 || !from.IsFinite() || !to.IsFinite()) return true;
        int x0 = Cell(Math.Min(from.X, to.X), _wallCell, _wallColumns);
        int x1 = Cell(Math.Max(from.X, to.X), _wallCell, _wallColumns);
        int y0 = Cell(Math.Min(from.Y, to.Y), _wallCell, _wallRows);
        int y1 = Cell(Math.Max(from.Y, to.Y), _wallCell, _wallRows);
        if ((x1 - x0 + 1) * (y1 - y0 + 1) > 32) return true;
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
