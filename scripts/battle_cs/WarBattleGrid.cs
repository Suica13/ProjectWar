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
    internal BattleThread Worker => Simulation.Worker;
    internal readonly BattleState Simulation = new();
    internal UnitActionBatch ActionBatch => Simulation.Actions;
    public long worker_batches => Worker.Batches;
    public void start_simulation() => Worker.Start();
    public void stop_simulation() => Worker.Dispose();

    private static readonly StringName State = "state_kernel", Hidden = "fog_hidden";
    internal WarUnitState[] Seats = [];
    internal UnitColumns StateColumns => Simulation.Units;
    // The melee pass runs after movement. Keep reading the live columns
    // between contacts: a counter can cancel the next actor's tackle.
    public int next_tackler(int start)
    {
        var data = StateColumns;
        for (int row = Math.Max(start, 0); row < data.tackle_remaining.Length; ++row)
            if (data.tackle_remaining[row] > 0 && data.hp[row] > 0)
                return row;
        return -1;
    }

    // The decision snapshot is immutable until finish_decisions. Movement
    // then writes these same rows. Later phases read the committed positions.
    internal Vector2[] PositionRows => _positions;
    internal Vector2[] VelocityRows => Simulation.Velocities;
    internal WarMotorKernel[] Motors = [];
    internal bool Isolated { get; private set; }
    internal readonly int[] SingleWork = [0];
    internal double[] MovementHeading => Simulation.Headings;

    // Prediction borrows the live seat. Its scratch positions never replace
    // the authority's weapon bindings or its network-visible columns.
    internal static WarBattleGrid Preview()
    {
        var view = new WarBattleGrid
        {
            Isolated = true, Seats = new WarUnitState[1], Units = new Node2D[1], Motors = new WarMotorKernel[1]
        };
        view.Simulation.Resize(1);
        return view;
    }

    internal Vector2[] DecisionPositions => _positions;
    internal bool HasDecisionPosition(int i) => (uint)i < (uint)_cells.Length && _cells[i] >= 0;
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
    private Vector2[] _positions => Simulation.Positions;
    private byte[] _state = [];
    private bool _thinking;

    public void finish_decisions() => _thinking = false;

    // Sample only velocities needed by avoidance. One member can be a
    // neighbor to many searchers. As with positions, never consult the
    // snapshot after movement starts or for an unbound preview actor.
    private int[] _velocityRound = [];
    private Vector2 DecisionVelocity(int i)
    {
        if (!_thinking) return ((CharacterBody2D)Units[i]).Velocity;
        if (_velocityRound[i] != _round)
        {
            _velocityRound[i] = _round;
            VelocityRows[i] = ((CharacterBody2D)Units[i]).Velocity;
        }
        return VelocityRows[i];
    }

    internal void SteeringSample(WarUnitState unit, bool wantVelocity, out Vector2 position, out Vector2 velocity)
    {
        int i = unit.actor_id;
        if (_thinking && (uint)i < Seats.Length && Seats[i] == unit && _cells[i] >= 0)
        {
            position = _positions[i];
            velocity = wantVelocity ? DecisionVelocity(i) : default;
            return;
        }
        position = unit.Body.Position;
        velocity = wantVelocity ? unit.Body.Velocity : default;
    }

    // Outside the read-only decision round, use the current seat data.
    // Both sources feed the same steering and scoring rules.
    private static readonly StringName Sight = "sight";

    private bool Eligible(int i) => _thinking ? (_state[i] & 7) == 3 :
        !Seats[i].exploded && Seats[i].hp > 0 && !Seats[i].awaiting_deployment;
    private int Seat(int i) => Seats[i].actor_id;
    private int Side(int i) => _thinking ? _state[i] >> 3 : Seats[i].team;
    private Vector2 Location(int i) => _thinking ? _positions[i] : Units[i].Position;
    private double HealthWeight(int i) => _thinking ? _healthWeights[i] : Seats[i].TargetWeight;

    // X/Y are the steering result, Z preserves the braking side effect.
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
            if (!Eligible(i) || Seat(i) == actor) continue;
            Vector2 away = origin - Location(i);
            if (away.LengthSquared() > radius * radius) continue;
            double gap = away.Length();
            bool friendly = staging && Side(i) == team;
            double limit = friendly ? spacing : 110;
            if (gap < limit)
            {
                var outward = gap > 1 ? away / (float)gap :
                    actor < Seat(i) ? Vector2.Right : Vector2.Left;
                separation += outward * (float)(1.0 - gap / limit) * (friendly ? 2.5f : 1.2f);
            }
            if (!friendly || !predict) continue;
            Vector2 velocity = DecisionVelocity(i);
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
        // The roster can change without changing length (pilot transfers).
        // Never let a removed seat retain the storage of an entire match.
        var prior = Seats;
        var previous = StateColumns;
        int n = actors.Count;
        var weapons = new WeaponRow[n];
        Units = new Node2D[n];
        Seats = new WarUnitState[n];
        Simulation.Resize(n);
        _published = false;
        _state = new byte[n];
        _healthWeights = new double[n];
        Array.Clear(_detail);
        Links = new int[n];
        _velocityRound = new int[n];
        _pressureRevision = -1;
        Motors = new WarMotorKernel[n];
        _previous = new int[n];
        _cells = new int[n];
        _focus = new int[n];
        for (int i = 0; i < n; i++)
        {
            Units[i] = (Node2D)actors[i].AsGodotObject();
            Seats[i] = Units[i].Get(State).As<WarUnitState>();
            Seats[i].Attach(StateColumns, i);
            Motors[i] = Seats[i].Motor;
            Seats[i].Weapons?.Attach(weapons, i);
        }
        // Surviving seats copied directly to the new columns. Detaching
        // everyone first allocated an entire set of one-row columns for
        // each unchanged seat whenever a pilot switched units.
        for (int i = 0; i < prior.Length; ++i)
        {
            var old = prior[i];
            if (!old.Owns(previous, i)) continue;
            old.draw_rig?.release_draw();
            old.Detach();
            old.Weapons?.Detach();
        }
    }

    // Reuse the same columns
    // across selections. The previous detail band gets a small advantage so
    // two nearby actors do not trade places with each camera movement.
    private float[] _distance = [];
    private int[] _rank = [];
    private byte[] _detail = [];

    public byte[] rig_budget(Vector2 camera, int quota)
    {
        int n = Units.Length;
        if (_detail.Length != n)
        {
            _distance = new float[n];
            _rank = new int[n];
            _detail = new byte[n];
        }
        int visible = 0;
        for (int i = 0; i < n; ++i)
        {
            var unit = Units[i];
            if (!IsInstanceValid(unit) || !unit.IsVisibleInTree()) continue;
            _distance[visible] = unit.Position.DistanceSquaredTo(camera) * (_detail[i] == 1 ? .8f : 1f);
            _rank[visible++] = i;
        }
        Array.Sort(_distance, _rank, 0, visible);
        Array.Clear(_detail);
        for (int i = 0; i < visible; ++i) _detail[_rank[i]] = (byte)(i < quota ? 1 : 2);
        return _detail;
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
    private bool _published;
    private int _hittable;

    public bool rebuild(GArray living, GArray hittable, bool thinking)
    {
        // Most frames have identical membership. Rebuild a typed scene list
        // only if its contents changed, without assuming the count is enough.
        bool refresh = !_published || living.Count != Living || hittable.Count != _hittable;
        var data = StateColumns;
        for (int i = 0; i < Seats.Length; ++i)
        {
            var seat = Seats[i];
            // A secondary query index can outlive a bind on the main one.
            bool local = seat.Owns(data, i);
            bool alive = (local ? data.hp[i] : seat.hp) > 0;
            bool gone = local ? data.exploded[i] : seat.exploded;
            byte status = (byte)(gone ? 0 : alive ? 3 : 1);
            refresh |= (_state[i] & 3) != status;
            _state[i] = status;
            if (!thinking || status == 0) continue;
            if (seat.actor_id != i || (uint)seat.team > 31)
            {
                thinking = false;
                continue;
            }
            _state[i] |= (byte)((seat.team << 3) | (seat.awaiting_deployment ? 4 : 0));
            if (alive) _healthWeights[i] = seat.TargetWeight;
        }
        ++_round;
        _thinking = thinking;
        if (thinking) Array.Fill(_focus, -1);
        if (refresh)
        {
            living.Clear();
            hittable.Clear();
            for (int i = 0; i < Units.Length; ++i)
            {
                if ((_state[i] & 1) == 0) continue;
                hittable.Add(Units[i]);
                if ((_state[i] & 2) != 0) living.Add(Units[i]);
            }
            Living = living.Count;
            _hittable = hittable.Count;
            _published = true;
        }
        Array.Fill(Heads, -1);
        for (int i = Units.Length - 1; i >= 0; i--)
        {
            if ((_state[i] & 1) != 0) Insert(i, Cell(_positions[i] = Units[i].Position));
            else _cells[i] = -1;
        }
        return thinking;
    }

    // Only diagnostics need a complete copy of the cell column.
    public int[] snapshot_cells() => _cells;

    public void relocate(int i, Vector2 at)
    {
        _positions[i] = at;
        RelocateTo(i, Cell(at));
    }

    private void RelocateTo(int i, int cell)
    {
        int old = _cells[i];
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
                !Seats[i].exploded && (wrecks || Seats[i].hp > 0))
                result.Add(other);
        }
    }

    private static readonly StringName LineClear = "line_clear";
    private (float Distance, int Rank, int Index)[] _lockOrder = [];

    // Static guns use the live grid before movement. Never return the whole
    // friendly formation to script just to reject it there. For acquisition
    // try the closest candidate first. Keep traversal order for equal ranges.
    public void turret_targets(GArray result, Vector2 center, double radius, int team)
    {
        result.Clear();
        if (Units.Length == 0) return;
        var cursor = new Cursor(this, center, radius);
        if (_lockOrder.Length < Units.Length) _lockOrder = new (float, int, int)[Units.Length];
        int count = 0;
        double limit = radius * radius;
        for (int i = cursor.Next(); i >= 0; i = cursor.Next())
        {
            var seat = Seats[i];
            if (seat.team == team || !seat.CanTarget || seat.entry_remaining > 0 || seat.invulnerable > 0) continue;
            float distance = center.DistanceSquaredTo(Units[i].Position);
            if (distance > limit) continue;
            _lockOrder[count] = (distance, count, i);
            ++count;
        }
        var list = _lockOrder.AsSpan(0, count);
        list.Sort();
        foreach (var entry in list) result.Add(Units[entry.Index]);
    }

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
            if (origin.DistanceTo(pos) > reach || Seats[entry.Index].team == team ||
                !Seats[entry.Index].CanTarget || (local && other.Get(Hidden).AsBool())) continue;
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
                Seats[i].team == team || !Seats[i].CanTarget ||
                (local && other.Get(Hidden).AsBool())) continue;
            best = d;
            target = other;
            if (d == 0) break;
        }
        return target;
    }
}
