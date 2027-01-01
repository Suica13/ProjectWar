using Godot;
using System;
using System.Collections.Generic;

namespace ProjectWar.Battle;

public partial class WarProjectileQuery
{
    // Plain input rows can be both interceptors and targets. All updates
    // share that row so a spent bullet cannot participate a second time.
    private sealed class InterceptionFrame
    {
        internal struct Round
        {
            internal int Index, Team;
            internal bool Bullet, Target, Spent;
            internal Vector2 Position, Velocity;
            internal double Health, Damage;
            internal readonly Vector2I Cell => (Vector2I)(Position / 256f);
        }

        private readonly Dictionary<Vector2I, int> _heads = new();
        private int[] _next = [];
        internal Round[] Rows = [];
        internal (int Missile, int Bullet)[] Pairs = [];
        internal int Count, Contacts;
        internal int UsedCells => _heads.Count;
        internal float Delta;

        internal void Begin(double delta, int size)
        {
            Count = Contacts = 0;
            Delta = (float)delta;
            if (Rows.Length >= size) return;
            int capacity = Math.Max(size, Math.Max(8, Rows.Length * 2));
            Rows = new Round[capacity];
            _next = new int[capacity];
        }

        internal void Trace()
        {
            // Reverse insertion preserves active shot order within each cell.
            for (int i = Count - 1; i >= 0; --i)
            {
                ref readonly var row = ref Rows[i];
                if (!row.Bullet) continue;
                var key = row.Cell;
                _next[i] = _heads.TryGetValue(key, out int head) ? head : -1;
                _heads[key] = i;
            }
            for (int i = 0; i < Count; ++i)
            {
                ref readonly var target = ref Rows[i];
                if (!target.Target) continue;
                var center = target.Cell;
                for (int x = -1; x <= 1; x++)
                for (int y = -1; y <= 1; y++)
                {
                    if (!_heads.TryGetValue(center + new Vector2I(x, y), out int j)) continue;
                    for (; j >= 0; j = _next[j])
                    {
                        ref readonly var b = ref Rows[j];
                        if (b.Team == target.Team) continue;
                        Vector2 relative = b.Position - target.Position;
                        Vector2 travel = (b.Velocity - target.Velocity) * Delta;
                        double t = Math.Clamp(-relative.Dot(travel) / Math.Max(0.0001, travel.LengthSquared()), 0, 1);
                        if ((relative + travel * (float)t).LengthSquared() > 900) continue;
                        if (Contacts == Pairs.Length) Array.Resize(ref Pairs, Math.Max(16, 2 * Contacts));
                        Pairs[Contacts++] = (i, j);
                    }
                }
            }
            _heads.Clear();
        }
    }

    private readonly InterceptionFrame _interceptions = new();
    private Action? _traceInterceptors;
    private static readonly StringName InterceptVisible = "line_clear";
    private double[] _interceptChanges = new double[1];
    public int active_interception_cells => _interceptions.UsedCells;
    public int interception_capacity => _interceptions.Rows.Length;
    public int interception_candidates => _interceptions.Contacts;

    public void begin_interception(double delta, int size) => _interceptions.Begin(delta, size);

    public void queue_intercept(int index, int team, Vector2 position, Vector2 velocity, bool bullet,
        bool target, double health, double damage)
    {
        _interceptions.Rows[_interceptions.Count++] = new()
        {
            Index = index, Position = position, Velocity = velocity, Team = team,
            Bullet = bullet, Target = target, Health = health, Damage = damage
        };
    }

    public double[] evaluate_interception(Node world)
    {
        var frame = _interceptions;
        Action job = _traceInterceptors ??= frame.Trace;
        if (_worker == null) job();
        else _worker.Run(job);

        // Scene visibility can only run on the main thread. Resolve it for
        // live contacts only; the worker has already culled all other pairs.
        int changes = 0;
        for (int i = 0; i < frame.Contacts; ++i)
        {
            var (target, round) = frame.Pairs[i];
            ref var missile = ref frame.Rows[target];
            ref var bullet = ref frame.Rows[round];
            if (missile.Spent || bullet.Spent ||
                !world.Call(InterceptVisible, bullet.Position, missile.Position).AsBool()) continue;
            bullet.Spent = true;
            missile.Health -= bullet.Damage;
            missile.Spent = missile.Health <= 0;
            int offset = 1 + 3 * changes++;
            if (offset + 3 > _interceptChanges.Length)
                Array.Resize(ref _interceptChanges, Math.Max(16, _interceptChanges.Length * 2));
            _interceptChanges[offset] = missile.Index;
            _interceptChanges[offset + 1] = bullet.Index;
            _interceptChanges[offset + 2] = missile.Health;
        }
        _interceptChanges[0] = changes;
        return _interceptChanges;
    }
}
