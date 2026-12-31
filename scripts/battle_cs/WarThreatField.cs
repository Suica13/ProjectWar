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
    private readonly record struct Flight(Vector2 Origin, Vector2 Direction, Vector2 Velocity,
        double Radius, double Life, int Team);
    private Flight[] _shots = [];

    private static Vector2I Bucket(Vector2 point) => (Vector2I)(point / Cell).Floor();

    public int update(int count, Vector2[] vectors, double[] values, bool refresh)
    {
        if (refresh)
        {
            _heads.Clear();
            _links.Clear();
            if (_shots.Length < count) Array.Resize(ref _shots, Math.Max(count, 2 * _shots.Length));
        }
        // Prepend in reverse so summing the forces keeps the source order.
        for (int i = count - 1; i >= 0; --i)
        {
            int j = i * 4;
            double ttl = values[j], radius = values[j + 2];
            if (ttl <= 0)
            {
                _shots[i] = default;
                continue;
            }
            var origin = vectors[2 * i];
            var direction = vectors[2 * i + 1];
            var velocity = direction * (float)values[j + 1];
            _shots[i] = new Flight(origin, direction, velocity, radius, ttl, (int)values[j + 3]);
            if (!refresh) continue;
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
