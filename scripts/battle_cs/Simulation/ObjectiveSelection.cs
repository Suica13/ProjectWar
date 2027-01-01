using Godot;
using System;

namespace ProjectWar.Battle;

// A snapshot never holds scene references. Stable comparisons keep the
// authored base/point order and the original tie-breaking across lanes.
internal static class ObjectiveSelection
{
    internal const double MaxSight = 3600, DefaultSight = 1380;
    internal static double Reach(double sensor) => Math.Clamp(sensor, DefaultSight, MaxSight);
    internal static bool InRange(Vector2 start, Vector2 end, double radius, double fraction)
    {
        var offset = (end - start).Abs();
        if (radius <= DefaultSight) return offset.X <= 1200 * fraction && offset.Y <= 675 * fraction;
        // Determine shape before scaling. A half-range sniper is still radial.
        double limit = radius * fraction;
        return offset.LengthSquared() <= limit * limit;
    }

    internal static (double fire, double rethink) Deadlines(double now, int id, int style) =>
        (now + (style == 0 ? 0.48 : style == 1 ? 0.65 : 0.85) + id % 5 * 0.07,
         now + (style == 0 ? 0.70 : style == 1 ? 0.90 : 1.20) + id % 7 * 0.07);

    internal readonly record struct Site(Vector2 Position, int Owner, double? Flank = null);
    internal readonly record struct Objective(Vector2 Position, bool Hq, int Point);

    internal static Objective Choose(Vector2 origin, Vector2 center, int team, int spawn,
        ReadOnlySpan<Site> bases, ReadOnlySpan<Site> points)
    {
        var goal = center;
        double nearest = double.PositiveInfinity;
        foreach (ref readonly var hq in bases)
        {
            if (hq.Owner == team) continue;
            double distance = origin.DistanceSquaredTo(hq.Position);
            if (distance >= nearest) continue;
            nearest = distance;
            goal = hq.Position;
        }
        var route = goal - origin;
        double length = route.Length(), norm = Math.Max(1, route.LengthSquared());
        int choice = -1;
        double best = double.PositiveInfinity;
        for (int i = 0; i < points.Length; ++i)
        {
            ref readonly var p = ref points[i];
            if (p.Owner == team) continue;
            double along = (p.Position - origin).Dot(route) / norm;
            if (along < -0.1 || along > 1.1) continue;
            double reach = origin.DistanceTo(p.Position);
            double extra = reach + p.Position.DistanceTo(goal) - length;
            double allowance = spawn % 3 == 1 ? p.Flank ?? 700 : 700;
            if (extra > allowance || reach + extra >= best) continue;
            best = reach + extra;
            choice = i;
        }
        return choice >= 0 ? new(points[choice].Position, false, choice) : new(goal, double.IsFinite(nearest), -1);
    }
}
