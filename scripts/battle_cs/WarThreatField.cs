using System;
using System.Collections.Generic;
using Godot;

namespace ProjectWar.Battle;

/// <summary>
/// Battle-local projectile threat map. Grid membership updates at the AI's
/// existing 100 ms interval. Geometry and allegiance are live each AI tick,
/// including for homing shots and a reused slot in the projectile pool.
/// </summary>
public partial class WarThreatField : RefCounted
{
    private const float Cell = 320f;
    private const int NoOwner = int.MinValue;
    private readonly Dictionary<Vector2I, int> _heads = new();
    private readonly record struct Entry(int Shot, int Next);
    private readonly List<Entry> _links = new(256);
    internal readonly record struct Flight(Vector2 Origin, Vector2 Direction, Vector2 Velocity,
        double Radius, double Life, int Team);
    private Flight[] _shots = [];

    private static Vector2I Bucket(Vector2 point) => (Vector2I)(point / Cell).Floor();

    // Membership is fixed until the next perception refresh, but rounds
    // can retire, be intercepted, or have their pooled Shot reused between
    // decisions. A slot alone is insufficient to identify a live round.
    private readonly record struct Source(int Row, long Generation);
    private Source[] _sources = [];
    private int[] _external = [];
    private int _size, _pending;
    public long sampled_rows { get; private set; }

    public int[] sample_flights(WarProjectileQuery query, int[] rows, bool refresh)
    {
        if (refresh)
        {
            _size = rows.Length;
            if (_size > _shots.Length)
            {
                int capacity = Math.Max(_size, 2 * _shots.Length);
                Array.Resize(ref _shots, capacity);
                Array.Resize(ref _sources, capacity);
                Array.Resize(ref _external, capacity);
            }
        }
        _pending = 0;
        for (int i = 0; i < _size; ++i)
        {
            if (refresh) _sources[i] = new(rows[i], query.FlightGeneration(rows[i]));
            var item = _sources[i];
            if (item.Generation != 0 && query.ReadThreat(item.Row, item.Generation, out _shots[i]))
            {
                ++sampled_rows;
                continue;
            }
            _external[_pending++] = i;
        }
        return _pending > 0 ? _external[.._pending] : Array.Empty<int>();
    }

    public int update(Vector2[] vectors, double[] values, bool refresh)
    {
        // Only missiles, indirect shots and slots changed after publication
        // need a script sample. Scatter into original order before indexing.
        for (int i = 0; i < _pending; ++i)
        {
            int j = i * 4;
            var direction = vectors[2 * i + 1];
            _shots[_external[i]] = values[j] <= 0 ? default : new Flight(
                vectors[2 * i], direction, direction * (float)values[j + 1],
                values[j + 2], values[j], (int)values[j + 3]);
        }
        if (!refresh) return _heads.Count;
        _heads.Clear();
        _links.Clear();
        // Prepend in reverse so summing the forces keeps the source order.
        for (int i = _size - 1; i >= 0; --i)
        {
            ref readonly var shot = ref _shots[i];
            if (shot.Life <= 0) continue;
            var origin = shot.Origin;
            var velocity = shot.Velocity;
            double ttl = shot.Life, radius = shot.Radius;
            var future = radius > 0 ? origin : origin + velocity * (float)Math.Min(0.55, ttl);
            var padding = Vector2.One * (radius > 0 ? (float)radius : 100f);
            var first = Bucket(origin.Min(future) - padding);
            var last = Bucket(origin.Max(future) + padding);
            for (int x = first.X; x <= last.X; ++x)
            for (int y = first.Y; y <= last.Y; ++y)
            {
                var key = new Vector2I(x, y);
                int next = _heads.GetValueOrDefault(key, -1);
                _heads[key] = _links.Count;
                _links.Add(new Entry(i, next));
            }
        }
        return _heads.Count;
    }

    public Vector2 avoid(Vector2 position, Vector2 velocity, int team, bool probe)
    {
        if (!_heads.TryGetValue(Bucket(position), out int head)) return Vector2.Zero;
        Vector2 result = default;
        for (int i = head; i >= 0; i = _links[i].Next)
        {
            ref readonly var shot = ref _shots[_links[i].Shot];
            if (shot.Life <= 0 || shot.Team == team || shot.Team == NoOwner) continue;
            Vector2 offset = position - shot.Origin;
            if (shot.Radius > 0)
            {
                if (shot.Life < 1.2 && offset.LengthSquared() < shot.Radius * shot.Radius)
                {
                    if (probe) return Vector2.One;
                    result += offset.Normalized() * (float)(1.0 - offset.Length() / shot.Radius);
                }
                continue;
            }
            Vector2 speed = shot.Velocity - velocity;
            double time = Math.Clamp(offset.Dot(speed) / Math.Max(1.0, speed.LengthSquared()), 0, 0.45);
            Vector2 miss = offset - speed * (float)time;
            if (miss.LengthSquared() > 8100) continue;
            if (probe) return Vector2.One;
            var side = shot.Direction.Orthogonal();
            if (side.Dot(offset) < 0) side = -side;
            result += side * (float)(1.0 - miss.Length() / 90.0) * (float)(1.0 - time);
        }
        return result.LimitLength();
    }
}
