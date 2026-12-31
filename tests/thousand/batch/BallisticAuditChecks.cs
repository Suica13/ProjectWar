using System;
using System.Numerics;

namespace Thousand;

// Deliberately quadratic and serial. No Grid, StaticMap.Trace, pooled shots
// or production contact helpers. Every shot sees all live opponents and walls.
internal static class BallisticAuditChecks
{
    private readonly record struct Box(double X, double Y, double Angle, double HalfX, double HalfY)
    {
        // Rotate the ray into box space and intersect the four edges.
        // Include starts inside a box, even for rays pointing out of it.
        internal double First(Vector2 start, Vector2 step)
        {
            var (sin, cos) = Math.SinCos(Angle);
            double x = (start.X - X) * cos + (start.Y - Y) * sin;
            double y = (start.Y - Y) * cos - (start.X - X) * sin;
            double dx = step.X * cos + step.Y * sin;
            double dy = step.Y * cos - step.X * sin;
            if (Math.Abs(x) <= HalfX && Math.Abs(y) <= HalfY) return 0;
            double first = double.PositiveInfinity;
            if (dx != 0)
            {
                double tx = ((dx > 0 ? -HalfX : HalfX) - x) / dx;
                if (tx >= 0 && tx <= 1 && Math.Abs(y + tx * dy) <= HalfY) first = tx;
            }
            if (dy != 0)
            {
                double ty = ((dy > 0 ? -HalfY : HalfY) - y) / dy;
                if (ty >= 0 && ty <= 1 && Math.Abs(x + ty * dx) <= HalfX) first = Math.Min(first, ty);
            }
            return first;
        }
    }

    private static double Hull(Vector2 center, double radius, Vector2 a, Vector2 step)
    {
        double x = center.X - (double)a.X, y = center.Y - (double)a.Y;
        if (x*x + y*y <= radius*radius) return 0;
        double vx = step.X, vy = step.Y, length = Math.Sqrt(vx*vx + vy*vy);
        double depth = (vx*x + vy*y) / length;
        double lateral = (vx*y - vy*x) / length;
        if (depth < 0 || Math.Abs(lateral) > radius) return double.PositiveInfinity;
        return (depth - Math.Sqrt(radius*radius - lateral*lateral)) / length;
    }

    internal static void Run()
    {
        // Same random inputs for one worker and multiple workers. Bits toggle
        // shields, static blockers and intentional overlaps independently.
        foreach (int workers in new[] { 1, 4 })
        for (int flags = 0; flags < 8; ++flags)
        for (int trial = 0; trial < 2; ++trial)
            CheckLayout(0x54730 + flags * 41 + trial, flags, workers);
        CheckWallPriority();
    }

    private static void CheckWallPriority()
    {
        // A flush hull and wall have the same time of entry. Previously
        // rounding the wall's fraction to float but retaining a double hull
        // fraction let about half of these coincident hits pass through.
        var s = new Sim(2);
        s.External = 0;
        s.ExternalDirection = Vector2.UnitX;
        s.ExternalMuzzle = Vector2.Zero;
        s.Pos[0] = new Vector2(-90, 10);
        s.Facing[0] = MathF.PI;
        s.Specs[0] = Sim.Default with { Spread = 0, BulletSpeed = 6000 };
        s.Shot[0] = true;
        s.Radius[1] = 5;
        for (int x = 1; x < 100; ++x)
        {
            s.Cover = null;
            s.AddCover(x, -20, x+2, 20);
            foreach (float offset in new[] { -.125f, 0f, .125f })
            {
                s.Pos[1] = new Vector2(x+5+offset, 0);
                s.Grid.Rebuild(s.Pos);
                s.Projectiles.Step();
                if (s.Projectiles.ImpactCount != (offset < 0 ? 1 : 0) || s.Projectiles.Count != 0)
                    throw new InvalidOperationException($"Ballistic wall/hull order x={x} offset={offset}");
            }
        }
    }

    private static void CheckLayout(int seed, int flags, int workers)
    {
        var rng = new Random(seed);
        const int n = 416;
        using var s = new Sim(n, workers);
        var p = s.Projectiles;
        float Sample(float lo, float hi) => lo + rng.NextSingle() * (hi - lo);
        Exception Fail(int id, string message) => new InvalidOperationException(
            $"Ballistic audit seed={seed} flags={flags} workers={workers} shooter={id}: {message}");

        var walls = new Box[(flags & 2) != 0 ? 20 : 0];
        for (int w = 0; w < walls.Length; ++w)
        {
            var a = new Vector2(Sample(-1050,900), Sample(-650,600));
            var b = a + new Vector2(Sample(2,290), Sample(4,150));
            if (w == 0) { a = new(-1280,-12); b = new(1280,12); }
            s.AddCover(b.X, a.Y, a.X, b.Y);
            walls[w] = new Box((a.X+(double)b.X)/2, (a.Y+(double)b.Y)/2, 0,
                (b.X-(double)a.X)/2, (b.Y-(double)a.Y)/2);
        }

        var boxes = new Box[n];
        var shielded = new bool[n];
        var live = new bool[n];
        for (int id = 0; id < n; ++id)
        {
            // Include clamped border buckets, tiny targets and paths spanning
            // several cells. One tick is long enough to tunnel through a hull.
            s.Pos[id] = new Vector2(Sample(-1200,1200), Sample(-790,790));
            s.Team[id] = id & 1;
            s.Facing[id] = Sample(-MathF.PI, MathF.PI);
            bool overlap = (flags & 4) != 0 && id % 8 < 2;
            if (overlap && (id & 1) != 0) s.Pos[id] = s.Pos[id-1];
            float speed = Sample(1200,32000);
            s.Specs[id] = Sim.Default with
            {
                Muzzle = overlap ? 0 : Sample(0,45), Spread = 0, Damage = 100, Impact = 0,
                Range = id % 9 == 0 ? speed * Sim.Dt * .625f : 1500, BulletSpeed = speed
            };
            s.Radius[id] = Sample(3,39);
            s.Shot[id] = true;
            live[id] = true;
            shielded[id] = (flags & 1) != 0 && id % 3 != 0;
            // Fragile targets die in a single hit. All shields break on hit.
            // Higher-ID shots can thus invalidate earlier ray predictions.
            s.Hp[id] = id % 5 == 0 && !shielded[id] ? 1 : 1000000;
            if (!shielded[id]) continue;
            p.Shield[id] = 1;
            var (sy, cx) = Math.SinCos(s.Facing[id]);
            boxes[id] = new Box(s.Pos[id].X + 15.6*cx + 44.2*sy, s.Pos[id].Y + 15.6*sy - 44.2*cx,
                s.Facing[id] + Math.PI/18, 31, 7);
        }

        s.Grid.Rebuild(s.Pos);
        p.Step();
        if (p.Fired != n || p.Dropped != 0) throw Fail(-1, "incomplete launch");
        int index = 0, remaining = p.Count, blocked = 0, guards = 0, overlaps = 0;
        for (int id = n - 1; id >= 0; --id)
        {
            var spec = s.Specs[id];
            var (sin, cos) = MathF.SinCos(s.Facing[id]);
            var dir = new Vector2(cos, sin);
            Vector2 a = s.Pos[id] + dir * spec.Muzzle;
            Vector2 step = dir * spec.BulletSpeed * MathF.Min(Sim.Dt, spec.Range / spec.BulletSpeed);
            int target = -1;
            bool guard = false;
            double best = double.PositiveInfinity;
            for (int j = 0; j < n; ++j)
            {
                if (!live[j] || s.Team[id] == s.Team[j]) continue;
                double body = Hull(s.Pos[j], s.Radius[j], a, step);
                double plate = shielded[j] ? boxes[j].First(a,step) : double.PositiveInfinity;
                double t = Math.Min(body, plate);
                if (t > 1 || t >= best) continue;
                best = t;
                target = j;
                guard = plate <= body;
            }
            double wall = double.PositiveInfinity;
            foreach (var box in walls) wall = Math.Min(wall, box.First(a, step));
            if (double.IsFinite(wall) && wall <= best) { ++blocked; continue; }
            if (target < 0)
            {
                if (spec.Range <= spec.BulletSpeed * Sim.Dt) continue;
                if (--remaining < 0 || Vector2.DistanceSquared(a + step, p.Position(remaining)) > 1e-5f)
                    throw Fail(id, "missing or displaced surviving round");
                continue;
            }
            if (index >= p.ImpactCount) throw Fail(id, $"missing contact on {target}");
            if (p.Attacker(index) != id || p.Victim(index) != target || p.ShieldHit(index) != guard ||
                p.ShieldBreak(index) != guard || Vector2.DistanceSquared(p.ImpactPosition(index), a + step*(float)best) > .0004f)
                throw Fail(id, $"expected {target} shield={guard} at {a+step*(float)best}, got " +
                    $"{p.Attacker(index)}->{p.Victim(index)} shield={p.ShieldHit(index)} at {p.ImpactPosition(index)}");
            ++index;
            if (best == 0) ++overlaps;
            if (guard) { shielded[target] = false; ++guards; }
            else if (target % 5 == 0 && !((flags & 1) != 0 && target % 3 != 0)) live[target] = false;
        }
        if (index != p.ImpactCount || remaining != 0 || index == 0 ||
            ((flags & 1) != 0 && guards == 0) || ((flags & 2) != 0 && blocked == 0) ||
            ((flags & 4) != 0 && overlaps == 0))
            throw Fail(-1, "coverage, impact or surviving round count mismatch");
    }
}
