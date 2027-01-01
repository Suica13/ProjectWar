using Godot;
using System;

namespace ProjectWar.Battle;

// Construction sites do not share target slots with units. The policy uses
// stable site IDs so the next scan tolerates dismantled or replaced towers.
internal static class BreachPolicy
{
    internal enum Facility { None, Headquarters, Wall, Tower, Other }
    internal const float Breach = 420, Waypoint = 225;
    internal const int Rays = 4;
    internal readonly record struct Site(string Id, Vector2 Position, Facility Kind, bool Online)
    {
        internal bool Hostile => Kind != Facility.None;
        internal bool Priority => Kind is Facility.Tower or Facility.Other;
    }

    internal static double Refresh(double now, int seat) => now + 0.7 + 0.05 * (seat % 7);

    internal readonly record struct Candidate(string Id, double Score, Vector2 Position);
    internal static void Rank(Span<Candidate> result, ref int count, in Site site, Vector2 origin, double radius)
    {
        if (!site.Priority || !site.Online) return;
        double squared = origin.DistanceSquaredTo(site.Position);
        if (squared > radius * radius) return;
        double score = squared * (site.Kind == Facility.Tower ? 0.55 : 1);
        int index = count;
        while (index > 0 && score < result[index - 1].Score) --index;
        if (index >= result.Length) return;
        if (count < result.Length) ++count;
        for (int i = count - 1; i > index; --i) result[i] = result[i - 1];
        result[index] = new(site.Id, score, site.Position);
    }

    internal readonly record struct Attack(Vector2 Origin, Vector2 Point, Vector2 Face, bool Direct,
        bool AllowMortar, bool Airborne, double Distance, double ToCenter)
    {
        internal bool Supports(in Engagement.Mount gun)
        {
            if (gun.Bomb || gun.Lock > 0) return false;
            if (gun.Mortar) return AllowMortar && ToCenter >= gun.Minimum && ToCenter <= gun.Range;
            return Direct && Distance <= gun.Range && (gun.Ranged || !Airborne && !gun.Counter);
        }
    }

    // The first equally rated mount wins, as in a normal engagement.
    internal struct Selection
    {
        internal int Index;
        internal double Score;
        internal bool Secondary;
        internal void Consider(int slot, in Engagement.Mount gun, bool secondary)
        {
            double score = gun.Rate * (secondary ? 0.6 : 1.0);
            if (score <= Score) return;
            Score = score;
            Index = slot;
            Secondary = secondary;
        }
    }
}
