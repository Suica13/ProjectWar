using System;
using System.Numerics;

namespace ProjectWar.Battle;

// A complete objective pulse reads one ordered roster, even if contact resolution
// has moved it since the last spatial rebuild. This module has no scene references.
internal sealed class ObjectivePass
{
    internal struct Outpost
    {
        internal Vector2 Center;
        internal double Radius2, Progress;
        internal int Owner, Capturing, A, B;
        internal bool Locked, Lost, Taken;
    }

    internal readonly record struct Occupant(Vector2 Position, int Team, bool Present);
    internal enum Transition { None, Expire, Secured, Advance, EndRetreat }
    internal readonly record struct Sector(int Stage, int Last, bool Expired, double RetreatUntil, double Now);
    internal Outpost[] Points = [];
    internal Occupant[] Actors = [];
    internal int[] Members = [];
    internal int ActorCount, PointCount;
    internal bool SectorRules;
    internal double Interval;
    internal readonly Action Step;

    internal ObjectivePass() => Step = Execute;

    internal void Reserve(int actors, int points)
    {
        ActorCount = actors;
        PointCount = points;
        if (Actors.Length < actors) Actors = new Occupant[actors];
        if (Points.Length < points) Points = new Outpost[points];
        int capacity = checked(actors * points);
        if (Members.Length < capacity) Members = new int[capacity];
    }

    internal ReadOnlySpan<int> Participants(int point) =>
        Members.AsSpan(point * ActorCount, Points[point].A + Points[point].B);

    private void Execute()
    {
        for (int p = 0; p < PointCount; p++)
        {
            ref var point = ref Points[p];
            point.Lost = point.Taken = false;
            point.A = point.B = 0;
            if (!point.Locked)
            {
                int member = p * ActorCount;
                for (int i = 0; i < ActorCount; ++i)
                {
                    ref readonly var row = ref Actors[i];
                    if (!row.Present || Vector2.DistanceSquared(row.Position, point.Center) > point.Radius2) continue;
                    Members[member++] = i;
                    if (row.Team == 0) point.A++; else point.B++;
                }
                Capture(ref point, Interval, SectorRules);
            }
        }
    }

    internal static Transition Next(in Sector sector, bool secured)
    {
        if (sector.Expired) return Transition.Expire;
        if (sector.RetreatUntil > 0)
            return sector.Now < sector.RetreatUntil ? Transition.None : Transition.EndRetreat;
        if (!secured) return Transition.None;
        return sector.Stage == sector.Last ? Transition.Secured : Transition.Advance;
    }

    private static void Capture(ref Outpost point, double seconds, bool sector)
    {
        int a = point.A, b = point.B;
        if (sector ? a == b && a != 0 : a > 0 && b > 0) return;
        int team = a > b ? 0 : a < b ? 1 : -1;
        if (team < 0)
        {
            point.Progress = point.Owner < 0 ? Math.Max(0, point.Progress - seconds / 24)
                                             : Math.Min(1, point.Progress + seconds / 24);
            return;
        }

        double amount = seconds / 8;
        if (sector)
        {
            double rate = 1 + Math.Min(1, (Math.Abs(a - b) - 1) * 0.35);
            amount *= Math.Min(a, b) > 0 ? rate * 0.7 : rate;
        }
        if (point.Owner == team) point.Progress = Math.Min(1, point.Progress + amount);
        else if (point.Owner >= 0 || point.Capturing != team)
        {
            point.Progress = Math.Max(0, point.Progress - amount);
            if (point.Progress >= 0.00001) return;
            point.Progress = 0;
            point.Lost = point.Owner >= 0;
            point.Owner = -1;
            point.Capturing = team;
        }
        else
        {
            point.Progress = Math.Min(1, point.Progress + amount);
            if (1 - point.Progress >= 0.00001 * point.Progress) return;
            point.Progress = 1;
            point.Taken = true;
            point.Owner = team;
        }
    }
}
