using System;
using System.Numerics;

namespace ProjectWar.Battle;

// All distances are measured from the attacking side. Reversing the map
// changes coordinates only, not lane order or the timing of a withdrawal.
internal sealed class WarFrontRules
{
    internal int Side, Stage;
    internal double Until, Width;
    internal bool Won;
    internal double[] Lines = [];
    internal int[] Limits = [];
    internal int Reinforcements;
    internal double RetreatSeconds;
    internal int Budget => (Stage + 1) * Reinforcements;
    internal int Limit => Limits[Stage];
    internal int Last => Limits.Length - 1;
    internal bool Retreat => Until > 0;
    internal bool Permits(int cost) => cost <= Limit;
    internal double Depth(double x) => Side == 0 ? x : Width - x;
    internal bool Behind(int team, double x) => team != Side && Depth(x) < Lines[Stage];
    internal int Boundary(int team) => Stage + (team == Side && !Retreat ? 1 : 0);
    internal int SecondsLeft(double now) => (int)Math.Ceiling(Math.Max(0, Until - now));

    internal void Restore(int stage, double until)
    {
        Stage = Math.Clamp(stage, 0, Last);
        Until = until;
    }

    internal readonly record struct Point(int Sector, int Owner, bool Locked, int Enemies,
        Vector2 Position)
    {
        internal bool Contested => !Locked && (Owner < 0 || Enemies > 0);
    }
    internal bool Deployable(in Point point, int team)
        => point.Sector <= Stage && point.Owner == team && !point.Contested;

    internal readonly record struct Destination(Vector2 Position, int Point);
    internal Destination Objective(ReadOnlySpan<Point> points, int team, int spawn, Vector2 at, bool transit)
    {
        int lanes = 0, threats = 0;
        foreach (ref readonly var p in points)
        {
            if (p.Sector != Stage) continue;
            ++lanes;
            if (p.Owner != team || p.Contested) ++threats;
        }
        if (lanes == 0) return new(at, -1);
        // Sentries hold their lanes when the rest of the team reinforces.
        bool defendLane = spawn % 6 >= 4 || threats == 0;
        int offset = spawn % (defendLane ? lanes : threats);
        for (int i = 0; i < points.Length; ++i)
        {
            ref readonly var p = ref points[i];
            if (p.Sector != Stage || (!defendLane && p.Owner == team && !p.Contested)) continue;
            if (offset-- > 0) continue;
            Vector2 destination = p.Position;
            if (Retreat && team == Side)
            {
                int rank = spawn / lanes;
                destination.X = (float)Depth(Lines[Stage] - 140.0 - (rank / 5) * 140.0);
                destination.Y += ((rank + 2) % 5 - 2) * 145;
                return new(destination, -1);
            }
            if (Retreat && !transit && Behind(team, at.X))
                return new(new((float)Depth(Lines[Stage] + 175.0), at.Y), -1);
            return new(destination, i);
        }
        return new(at, -1);
    }

    // ObjectivePass.Next is the only sector transition rule. On withdrawal
    // expiry, fatalities must be published before unlocking the objectives.
    internal void Apply(ObjectivePass.Transition change, double now)
    {
        switch (change)
        {
            case ObjectivePass.Transition.Expire:
            case ObjectivePass.Transition.Secured:
                Won = change == ObjectivePass.Transition.Secured;
                break;
            case ObjectivePass.Transition.Advance:
                ++Stage;
                Until = now + RetreatSeconds;
                break;
            case ObjectivePass.Transition.EndRetreat:
                Until = 0;
                break;
        }
    }
}
