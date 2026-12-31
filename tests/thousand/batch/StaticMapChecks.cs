using System;
using System.Numerics;
using System.Threading.Tasks;

namespace Thousand;

internal static class StaticMapChecks
{
    private static void Check(bool pass, string failure)
    {
        if (!pass) throw new InvalidOperationException("StaticMap: " + failure);
    }

    private static void Close(float actual, float expected, string label)
    {
        if (!(MathF.Abs(actual - expected) <= 0.0001f))
            throw new InvalidOperationException($"StaticMap: {label} expected {expected}, got {actual}");
    }

    internal static void Run()
    {
        var map = new StaticMap(new Vector2(-512), new Vector2(512));
        var left = new Vector2(-200, 0);
        var right = new Vector2(200, 0);
        Check(float.IsPositiveInfinity(map.Trace(left, right, 0)), "empty space");
        map.Add(new Vector2(80, -25), new Vector2(100, 25));
        map.Add(new Vector2(15, 60), new Vector2(-15, -60));
        Close(map.Trace(left, right, 0), 185f / 400, "nearest box, reversed corners");
        Close(map.Trace(right, left, 0), 0.25f, "reversed ray");
        Close(map.Trace(left, right, 5), 0.45f, "radius");
        Close(map.Trace(left, new Vector2(-15, 0), 0), 1, "end contact");
        Close(map.Trace(Vector2.Zero, right, 0), 0, "inside");
        Close(map.Trace(new(-15, -80), new(-15, 80), 0), 0.125f, "parallel edge");
        Close(map.Trace(new(-40, -64), new(40, -64), 5), 22f / 80, "rounded corner");
        Close(map.Trace(new(-40, -65), new(40, -65), 5), 25f / 80, "tangent");
        Check(float.IsPositiveInfinity(map.Trace(new(-40, -66), new(40, -66), 5)), "parallel miss");
        Check(float.IsPositiveInfinity(map.Trace(new(-19, -64), new(-19, -64), 5)), "square corner false hit");
        Close(map.Trace(new(-18, -64), new(-18, -64), 5), 0, "stationary contact");

        var p = map.Slide(new(-60, -20), new(60, 20), 5);
        Check(MathF.Abs(p.X + 20) < 0.01f && MathF.Abs(p.Y - 20) < 0.01f, "slide against face");
        Check(map.Slide(new(-20, 0), new(-40, 0), 5) == new Vector2(-40, 0), "leave contact");
        map.Add(new(-80, 20), new(-15, 24));
        p = map.Slide(new(-60, -20), new(60, 20), 5);
        Check(MathF.Abs(p.X + 20) < 0.01f && MathF.Abs(p.Y - 15) < 0.01f, "second wall");

        var lane = new StaticMap(new Vector2(-600), new Vector2(600));
        lane.Add(new(-15, -60), new(15, 60));
        Check(lane.Steer(left, left, 5) == Vector2.Zero, "already there");
        Check(lane.Steer(new(-20, -90), new(30, -90), 5) == Vector2.UnitX, "direct route");
        p = new Vector2(-110, 0);
        var goal = new Vector2(110, 0);
        for (int step = 0; step < 200 && Vector2.Distance(p, goal) > 2; step++)
        {
            var heading = lane.Steer(p, goal, 5);
            Close(heading.Length(), 1, "normalized steering");
            p = lane.Slide(p, p + 2 * heading, 5);
            Check(float.IsPositiveInfinity(lane.Trace(p, p, 4.99f)), "steered into wall");
        }
        Check(Vector2.Distance(p, goal) <= 2, "route around two corners");

        lane.Add(new(-550, 100), new(550, 101));
        // A query starting several cells after the wall's first bucket
        // must still see that wall. Exercise concurrent read-only queries.
        Parallel.For(0, 128, k =>
        {
            float x = k * 8 - 500;
            Close(lane.Trace(new(x, 70), new(x, 170), 0), 0.3f, "parallel multi-cell wall");
        });
    }
}
