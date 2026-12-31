using System;
using System.Collections.Generic;
using System.Numerics;

namespace Thousand;

/// <summary>
/// Flat arena cover. Add boxes before starting the simulation, then all
/// queries are read-only and allocation-free, including parallel sweeps.
/// Min/max define the spatial index. Map boundaries belong to the motor.
/// </summary>
internal sealed class StaticMap
{
    private const float InverseCell = 1f / 192f;
    private readonly Vector2 _min, _max;
    private readonly int _cols, _rows;
    private readonly List<Box>?[] _cells;
    private readonly record struct Box(Vector2 Lo, Vector2 Hi, int Col, int Row);
    private readonly record struct Contact(float Time, Vector2 Normal, Box Wall);
    private static readonly Contact None = new(float.PositiveInfinity, default, default);

    internal StaticMap(Vector2 min, Vector2 max)
    {
        _min = min;
        _max = max;
        _cols = 1 + (int)((max.X - min.X) * InverseCell);
        _rows = 1 + (int)((max.Y - min.Y) * InverseCell);
        _cells = new List<Box>?[_cols * _rows];
    }

    private int Col(float x) => Math.Clamp((int)((x - _min.X) * InverseCell), 0, _cols - 1);
    private int Row(float y) => Math.Clamp((int)((y - _min.Y) * InverseCell), 0, _rows - 1);

    internal void Add(Vector2 from, Vector2 to)
    {
        var lo = Vector2.Min(from, to);
        var hi = Vector2.Max(from, to);
        var box = new Box(lo, hi, Col(lo.X), Row(lo.Y));
        int right = Col(hi.X), bottom = Row(hi.Y);
        for (int y = box.Row; y <= bottom; y++)
        for (int x = box.Col; x <= right; x++)
            (_cells[y * _cols + x] ??= new List<Box>()).Add(box);
    }

    internal float Trace(Vector2 a, Vector2 b, float radius) =>
        First(a, b, radius, false).Time;

    private Contact First(Vector2 a, Vector2 b, float radius, bool moving)
    {
        var delta = b - a;
        var best = None;
        int left = Col(MathF.Min(a.X, b.X) - radius), right = Col(MathF.Max(a.X, b.X) + radius);
        int top = Row(MathF.Min(a.Y, b.Y) - radius), bottom = Row(MathF.Max(a.Y, b.Y) + radius);
        for (int y = top; y <= bottom; y++)
        for (int x = left; x <= right; x++)
        {
            var cell = _cells[y * _cols + x];
            if (cell is null) continue;
            foreach (var box in cell)
            {
                // Visit a long wall only at the first cell shared with
                // the query. No global visited flags or worker-local sets.
                if ((x != left && x != box.Col) || (y != top && y != box.Row)) continue;
                var hit = Sweep(box, a, delta, radius);
                if (hit.Time >= best.Time) continue;
                if (moving && Vector2.Dot(delta, hit.Normal) >= 0) continue;
                best = hit;
                if (best.Time == 0) return best;
            }
        }
        return best;
    }

    private static bool Slab(float p, float d, float lo, float hi, Vector2 axis,
        ref float enter, ref float leave, ref Vector2 normal)
    {
        if (d == 0) return p >= lo && p <= hi;
        float near = ((d > 0 ? lo : hi) - p) / d;
        float far = ((d > 0 ? hi : lo) - p) / d;
        if (near > enter)
        {
            enter = near;
            normal = d > 0 ? -axis : axis;
        }
        leave = MathF.Min(leave, far);
        return enter <= leave;
    }

    private static Contact Sweep(in Box box, Vector2 a, Vector2 d, float radius)
    {
        var lo = box.Lo;
        var hi = box.Hi;
        float t = 0, end = 1;
        var normal = Vector2.Zero;
        if (!Slab(a.X, d.X, lo.X - radius, hi.X + radius, Vector2.UnitX, ref t, ref end, ref normal) ||
            !Slab(a.Y, d.Y, lo.Y - radius, hi.Y + radius, Vector2.UnitY, ref t, ref end, ref normal))
            return None;

        var p = a + d * t;
        var nearest = Vector2.Clamp(p, lo, hi);
        var outside = p - nearest;
        if (t == 0 && outside.LengthSquared() <= radius * radius)
        {
            if (outside.LengthSquared() > 0) normal = Vector2.Normalize(outside);
            else
            {
                // A trace starting inside is a hit. Sliding must be able to
                // leave along the nearest outward normal instead of sticking.
                float x = MathF.Min(a.X - lo.X, hi.X - a.X);
                float y = MathF.Min(a.Y - lo.Y, hi.Y - a.Y);
                normal = x <= y
                    ? (a.X - lo.X <= hi.X - a.X ? -Vector2.UnitX : Vector2.UnitX)
                    : (a.Y - lo.Y <= hi.Y - a.Y ? -Vector2.UnitY : Vector2.UnitY);
            }
            return new Contact(0, normal, box);
        }
        if (radius <= 0 || outside.X == 0 || outside.Y == 0)
            return new Contact(t, normal, box);

        // The expanded rectangle overestimates a swept circle near a
        // corner. Solve the entry against that corner's round cap.
        var q = a - nearest;
        double len2 = (double)d.X * d.X + (double)d.Y * d.Y;
        double projection = (double)q.X * d.X + (double)q.Y * d.Y;
        if (projection >= 0 || len2 == 0) return None;
        double cross = (double)q.X * d.Y - (double)q.Y * d.X;
        double disc = (double)radius * radius * len2 - cross * cross;
        if (disc < 0) return None;
        float entry = (float)((-projection - Math.Sqrt(disc)) / len2);
        if (entry > end) return None;
        entry = MathF.Max(t, entry);
        var n = q + d * entry;
        if (n.LengthSquared() > 0) normal = Vector2.Normalize(n);
        return new Contact(entry, normal, box);
    }

    // Return a position, resolving face contact then any secondary corner.
    internal Vector2 Slide(Vector2 from, Vector2 to, float radius)
    {
        for (int pass = 0; pass < 3; pass++)
        {
            var d = to - from;
            if (d == Vector2.Zero) return from;
            var hit = First(from, to, radius, true);
            if (!float.IsFinite(hit.Time)) return to;
            from += d * hit.Time;
            // Leave a tiny clearance for roundoff at the contact point.
            if (hit.Time > 0) from += hit.Normal * 0.001f;
            var tangent = d - hit.Normal * Vector2.Dot(d, hit.Normal);
            to = from + tangent * (1f - hit.Time);
        }
        return from;
    }

    private static Vector2 Direction(Vector2 d) =>
        d.LengthSquared() > 1e-10f ? Vector2.Normalize(d) : Vector2.Zero;

    // Local steering only. Cost both ends of the first blocking wall and
    // prefer a visible second corner over doubling back to the first one.
    internal Vector2 Steer(Vector2 from, Vector2 target, float radius)
    {
        var direct = target - from;
        if (direct.LengthSquared() < 1e-10f) return Vector2.Zero;
        var hit = First(from, target, radius, true);
        if (!float.IsFinite(hit.Time)) return Direction(direct);

        var wall = hit.Wall;
        var padding = new Vector2(radius + 2);
        var lo = wall.Lo - padding;
        var hi = wall.Hi + padding;
        Span<Vector2> corners = stackalloc Vector2[4]
        {
            lo, new Vector2(hi.X, lo.Y), hi, new Vector2(lo.X, hi.Y)
        };
        Span<float> finish = stackalloc float[4];
        for (int i = 0; i < 4; i++)
        {
            var c = corners[i];
            finish[i] = Vector2.Clamp(c, _min, _max) != c ||
                float.IsFinite(Sweep(wall, c, target - c, radius).Time)
                ? float.PositiveInfinity : Vector2.Distance(c, target);
        }

        var best = Vector2.Zero;
        float cost = float.PositiveInfinity;
        for (int i = 0; i < 4; i++)
        {
            var c = corners[i];
            var delta = c - from;
            if (delta.LengthSquared() < 1e-8f || Vector2.Clamp(c, _min, _max) != c) continue;
            float rest = finish[i];
            if (!float.IsFinite(rest))
            {
                int prev = (i + 3) & 3, next = (i + 1) & 3;
                rest = 0.05f + MathF.Min(finish[prev] + Vector2.Distance(c, corners[prev]),
                    finish[next] + Vector2.Distance(c, corners[next]));
            }
            float candidate = delta.Length() + rest;
            if (candidate >= cost || float.IsFinite(First(from, c, radius, true).Time)) continue;
            best = delta;
            cost = candidate;
        }
        if (float.IsFinite(cost)) return Direction(best);
        // A second obstacle may hide both candidate corners. Follow the
        // nearest wall rather than trying to walk through it.
        var tangent = new Vector2(-hit.Normal.Y, hit.Normal.X);
        return Vector2.Dot(tangent, direct) < 0 ? -tangent : tangent;
    }
}
