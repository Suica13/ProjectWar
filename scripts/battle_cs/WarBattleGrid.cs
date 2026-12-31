using Godot;
using System;
using GArray = Godot.Collections.Array;

namespace ProjectWar.Battle;

/// <summary>
/// One index per battlefield. AI, aiming, splash damage and projectile probes
/// see the same linked lists. All reads of scene state stay on the main thread.
/// </summary>
public partial class WarBattleGrid : RefCounted
{
    private static readonly StringName Hp = "hp", Exploded = "exploded", Team = "team",
        Pending = "awaiting_deployment", Hidden = "fog_hidden";
    internal Node2D[] Units = [];
    internal int[] Heads = [], Links = [];
    internal int Columns, Living;
    internal double Size;
    private int _rows;
    private int[] _cells = [], _previous = [];
    private readonly record struct CellRange(int X, int Y, int Right, int Bottom)
    {
        public int Count => (Right - X + 1) * (Bottom - Y + 1);
    }

    // A decision round precedes movement, damage and projectile resolution.
    // Snapshot positions and admission bits only for that read-only round.
    private Vector2[] _positions = [];
    private byte[] _state = [];
    private bool _thinking;

    public void finish_decisions() => _thinking = false;

    // X/Y are the steering result, Z preserves the braking side effect. The
    // accumulation order and scalar -> Vector2 rounding mirror staging.gd.
    public Vector3 avoid_neighbors(int actor, int team, Vector2 origin, Vector2 move,
        Vector2 travel, bool staging, bool predict, double spacing)
    {
        var forward = predict ? move.Normalized() : default;
        var lateral = forward.Orthogonal();
        var separation = Vector2.Zero;
        bool brake = false;
        double radius = staging ? 240 : 110;
        var cursor = new Cursor(this, origin, radius);
        for (int i = cursor.Next(); i >= 0; i = cursor.Next())
        {
            if (i == actor || (_state[i] & 7) != 3) continue;
            Vector2 away = origin - _positions[i];
            if (away.LengthSquared() > radius * radius) continue;
            double gap = away.Length();
            bool friendly = staging && (_state[i] >> 3) == team;
            double limit = friendly ? spacing : 110;
            if (gap < limit)
            {
                var outward = gap > 1 ? away / (float)gap :
                    actor < i ? Vector2.Right : Vector2.Left;
                separation += outward * (float)(1.0 - gap / limit) * (friendly ? 2.5f : 1.2f);
            }
            if (!friendly || !predict) continue;
            Vector2 velocity = ((CharacterBody2D)Units[i]).Velocity;
            var closing = travel - velocity;
            if (closing.Dot(away) < 0)
            {
                double t = Math.Clamp(-away.Dot(closing) / Math.Max(1.0, closing.LengthSquared()), 0, 0.58);
                var miss = away + closing * (float)t;
                if (miss.LengthSquared() < spacing * spacing)
                {
                    brake = true;
                    float weight = (float)(1.0 - miss.Length() / spacing);
                    separation += away.Normalized() * weight;
                    if (miss.LengthSquared() > 16) separation += miss.Normalized() * weight;
                }
            }
            if (move.Dot(away) < 0)
            {
                double side = away.Dot(lateral);
                if (Math.Abs(side) < 70)
                {
                    double weight = Math.Clamp((160.0 - gap) / 85.0, 0, 1) * (1.0 - Math.Abs(side) / 70.0);
                    float pass = Math.Abs(side) < 8 || velocity.Dot(forward) < -20 ? 1 : Math.Sign(side);
                    separation += (lateral * pass - forward * 0.75f) * (float)weight;
                }
            }
        }
        var result = (move + separation).LimitLength();
        return new Vector3(result.X, result.Y, brake ? 1 : 0);
    }

    // Only flat maps can skip the height/cover predicate. The pressure
    // dictionary belongs to this exact AI round, including the original
    // threat-refresh interval. A first-hit tie always keeps the earlier unit.
    public Node2D? choose_target(Vector2 origin, int team, double radius, Godot.Collections.Dictionary pressure)
    {
        var cursor = new Cursor(this, origin, radius);
        Node2D? target = null;
        double best = double.PositiveInfinity;
        for (int i = cursor.Next(); i >= 0; i = cursor.Next())
        {
            if ((_state[i] & 7) != 3 || (_state[i] >> 3) == team) continue;
            Vector2 offset = (_positions[i] - origin).Abs();
            if (radius <= 1380 && (offset.X > 1200 || offset.Y > 675)) continue;
            double squared = offset.LengthSquared();
            if (squared > radius * radius) continue;
            // Many searchers visit the same enemy. Fetch its focus once
            // per decision round, after the optional threat refresh.
            ref int focus = ref _focus[i];
            if (focus < 0)
            {
                if (pressure.TryGetValue(i, out var p))
                {
                    focus = p.AsInt32();
                    p.Dispose();
                }
                else focus = 0;
            }
            double score = squared * _healthWeights[i] * (1.0 + 0.12 * focus);
            if (score >= best) continue;
            target = Units[i];
            best = score;
        }
        return target;
    }

    private int[] _focus = [];
    private double[] _healthWeights = [];

    public void configure(int width, int height, double cell)
    {
        Columns = width;
        _rows = height;
        Size = cell;
        Heads = new int[width * height];
        Array.Fill(Heads, -1);
    }

    public void bind_roster(GArray actors)
    {
        int n = actors.Count;
        Units = new Node2D[n];
        Links = new int[n];
        _positions = new Vector2[n];
        _previous = new int[n];
        _cells = new int[n];
        _focus = new int[n];
        for (int i = 0; i < n; i++)
            Units[i] = (Node2D)actors[i].AsGodotObject();
    }

    private int Column(double x) => Math.Clamp((int)(x / Size), 0, Columns - 1);
    private int Row(double y) => Math.Clamp((int)(y / Size), 0, _rows - 1);
    private int Cell(Vector2 p) => Row(p.Y) * Columns + Column(p.X);
    private CellRange Bounds(Vector2 p, double r) =>
        new(Column(p.X - r), Row(p.Y - r), Column(p.X + r), Row(p.Y + r));

    private void Insert(int i, int cell)
    {
        int first = Heads[cell];
        if (first >= 0) _previous[first] = i;
        _previous[i] = -1;
        Links[i] = first;
        Heads[cell] = i;
        _cells[i] = cell;
    }

    // Eligibility is sampled in the existing roster pass. A newly spawned actor
    // may join later in the same tick, so query live flags for actual hits.
    public int[] rebuild(byte[] included, int living, double[] healthWeights, bool thinking)
    {
        _thinking = thinking;
        if (thinking) Array.Fill(_focus, -1);
        _healthWeights = healthWeights;
        _state = included;
        Living = living;
        Array.Fill(Heads, -1);
        for (int i = Units.Length - 1; i >= 0; i--)
        {
            if ((included[i] & 1) != 0) Insert(i, Cell(_positions[i] = Units[i].Position));
            else _cells[i] = -1;
        }
        // PackedInt32Array is copied once. The actor loop can now avoid a
        // managed call for every move that stays inside the same bucket.
        return _cells;
    }

    public void relocate(int i, Vector2 at)
    {
        int old = _cells[i], cell = Cell(at);
        if (cell == old) return;
        if (old >= 0)
        {
            int before = _previous[i], after = Links[i];
            if (before == -1) Heads[old] = after;
            else Links[before] = after;
            if (after >= 0) _previous[after] = before;
        }
        Insert(i, cell);
    }

    // The wide query visits the roster directly. For small circles preserve
    // x-major, then y-major order and most recently relocated unit first.
    private ref struct Cursor
    {
        private readonly WarBattleGrid _grid;
        private readonly CellRange _cells;
        private readonly bool _wide;
        private int _x, _y, _next;
        internal Cursor(WarBattleGrid grid, Vector2 p, double r)
        {
            _grid = grid;
            _cells = grid.Bounds(p, r);
            _wide = _cells.Count > grid.Living;
            _x = _cells.X;
            _y = _cells.Y;
            _next = _wide ? 0 : -1;
        }

        internal int Next()
        {
            if (_wide) return _next < _grid.Units.Length ? _next++ : -1;
            while (_next < 0)
            {
                if (_x > _cells.Right) return -1;
                _next = _grid.Heads[_y * _grid.Columns + _x];
                if (++_y > _cells.Bottom) { _x++; _y = _cells.Y; }
            }
            int hit = _next;
            _next = _grid.Links[hit];
            return hit;
        }
    }

    public void query_into(GArray result, Vector2 at, double radius, bool wrecks)
    {
        result.Clear();
        var cursor = new Cursor(this, at, radius);
        double limit = radius * radius;
        for (int i = cursor.Next(); i >= 0; i = cursor.Next())
        {
            Node2D other = Units[i];
            if (_thinking)
            {
                if ((_state[i] & (wrecks ? 1 : 2)) != 0 && at.DistanceSquaredTo(_positions[i]) <= limit)
                    result.Add(other);
                continue;
            }
            if (at.DistanceSquaredTo(other.Position) <= limit &&
                !other.Get(Exploded).AsBool() && (wrecks || other.Get(Hp).AsDouble() > 0))
                result.Add(other);
        }
    }

    private static readonly StringName LineClear = "line_clear";
    private (float Distance, int Rank, int Index)[] _lockOrder = [];

    // Only needed when the nearest conventional seeker target was occluded.
    // Sort cheap geometry first, then stop at the first live, visible target.
    // Traversal rank breaks equal-distance ties exactly as query_into does.
    public Node2D? visible_alternative(Node world, Vector2 origin, int team, bool local,
        Vector2 at, double radius, double reach, Node2D blocked)
    {
        var cursor = new Cursor(this, at, radius);
        if (_lockOrder.Length < Units.Length) _lockOrder = new (float, int, int)[Units.Length];
        var list = _lockOrder.AsSpan();
        int count = 0;
        double limit = radius * radius;
        for (int i = cursor.Next(); i >= 0; i = cursor.Next())
        {
            var other = Units[i];
            if (other == blocked) continue;
            float distance = at.DistanceSquaredTo(other.Position);
            if (distance > limit) continue;
            list[count] = (distance, count, i);
            count++;
        }

        list = list[..count];
        list.Sort();
        foreach (var entry in list)
        {
            Node2D other = Units[entry.Index];
            Vector2 pos = other.Position;
            if (origin.DistanceTo(pos) > reach || other.Get(Team).AsInt32() == team ||
                other.Get(Exploded).AsBool() || other.Get(Hp).AsDouble() <= 0 ||
                other.Get(Pending).AsBool() || (local && other.Get(Hidden).AsBool())) continue;
            if (world.Call(LineClear, origin, pos).AsBool()) return other;
        }
        return null;
    }

    public Node2D? nearest_lock(Vector2 origin, int team, bool local, Vector2 at, double radius, double reach)
    {
        var cursor = new Cursor(this, at, radius);
        double best = double.PositiveInfinity, limit = radius * radius;
        Node2D? target = null;
        for (int i = cursor.Next(); i >= 0; i = cursor.Next())
        {
            Node2D other = Units[i];
            var pos = other.Position;
            double d = at.DistanceSquaredTo(pos);
            if (d >= best || d > limit || origin.DistanceTo(pos) > reach ||
                other.Get(Team).AsInt32() == team || other.Get(Exploded).AsBool() ||
                other.Get(Hp).AsDouble() <= 0 || other.Get(Pending).AsBool() ||
                (local && other.Get(Hidden).AsBool())) continue;
            best = d;
            target = other;
            if (d == 0) break;
        }
        return target;
    }
}
