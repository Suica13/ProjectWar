using System;
using Godot;

namespace ProjectWar.Battle;

internal sealed class Waypoints
{
    private const float Radius = 55;
    private Vector2[] _path = [];
    private int _start;
    internal int Count => _path.Length - _start;
    internal Vector2 this[int i] => _path[_start + i];
    internal Vector2[] Snapshot => _start == 0 ? _path : _path[_start..];

    internal void Replace(Vector2[] route)
    {
        _path = route;
        _start = 0;
    }

    internal bool NeedsRoute(Vector2 pos, Vector2 destination, Vector2 previousGoal,
        Vector2 previousPosition, bool jumping) =>
        previousGoal.DistanceSquaredTo(destination) > 128 * 128 ||
        previousPosition.DistanceSquaredTo(pos) < 20 * 20 ||
        (Count == 0 ? pos.DistanceSquaredTo(destination) > 100 * 100 :
            !jumping && pos.DistanceSquaredTo(this[0]) > 384 * 384);

    internal void Retire(Vector2 previous, Vector2 pos)
    {
        Vector2 delta = pos - previous;
        float length2 = delta.LengthSquared();
        while (Count > 0)
        {
            Vector2 offset = this[0] - previous;
            float t = length2 < 1e-10f ? 0 : Math.Clamp(offset.Dot(delta) / length2, 0, 1);
            if (this[0].DistanceSquaredTo(previous + delta * t) >= Radius * Radius) break;
            ++_start;
        }
    }

    internal Vector2 Ground(Vector2 pos, Vector2 velocity, double thrust, bool hover, bool vehicle,
        out bool braking)
    {
        braking = true;
        if (Count == 0) return default;
        var direction = pos.DirectionTo(this[0]);
        double speed = Math.Max(velocity.Length(), thrust);
        double stopping = Radius + 0.35 * speed;
        var offset = _path[^1] - pos;
        double coast = hover ? 0.64 : 0.32;
        double approach = stopping + coast * speed;
        if (offset.LengthSquared() < approach * approach)
        {
            if (Count != 1 || vehicle) return direction;
            double remaining = offset.Length() - velocity.Dot(direction) * coast;
            return remaining <= Radius * 0.5 ? default : direction * (float)Math.Min(1, remaining / Radius);
        }
        braking = Count > 1 && pos.DistanceSquaredTo(this[0]) < stopping * stopping &&
            direction.Dot(this[0].DirectionTo(this[1])) < 0.8;
        return direction;
    }

    internal static Vector2 Coast(Vector2 offset, Vector2 velocity, double tau, double cruise,
        double walk, out bool braking)
    {
        var correction = offset - velocity * (float)tau;
        double clearance = offset.Length();
        double stopping = Math.Max(cruise * 1.5, velocity.Length()) * (tau + 0.32);
        braking = clearance < stopping || correction.Dot(offset) <= 0;
        if (clearance < 44 || correction.LengthSquared() < 16 * 16) return default;
        double throttle = Math.Clamp(correction.Length() / Math.Max(55, walk * 0.65), 0, 1);
        return correction.Normalized() * (float)throttle;
    }

    internal static Vector2 Dock(Vector2 offset, Vector2 velocity, double coast, bool vehicle, double walk)
    {
        var correction = offset - velocity * (float)coast;
        if (offset.LengthSquared() < 18 * 18 || correction.LengthSquared() < 12 * 12 ||
            vehicle && correction.Dot(offset) <= 0) return default;
        return (correction / (float)Math.Max(55, walk * coast)).LimitLength();
    }
}
