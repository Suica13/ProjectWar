using Godot;
using System;

namespace ProjectWar.Battle;

// An interrupted visit loses its two-second warm-up immediately. Resupply
// credit is only the part of this pulse spent past the warm-up boundary.
internal sealed class SupplyPass
{
    internal readonly record struct Zone(int Team, Vector2 Center, double RadiusSquared);
    internal readonly record struct Visit(int Team, Vector2 Position, double Idle, bool Eligible);
    internal readonly record struct Grant(double Idle, double Active)
    {
        internal bool Ready => Idle >= 2;
    }

    internal Zone[] Zones = new Zone[16];
    internal Visit[] Input = [];
    internal Grant[] Output = [];
    internal readonly Action Step;
    private int _count, _zoneCount;
    private double _seconds;
    internal SupplyPass() => Step = Run;

    internal void ReserveZones(int count)
    {
        if (count > Zones.Length) Array.Resize(ref Zones, Math.Max(count, Zones.Length * 2));
    }

    internal void Begin(int count, int zones, double seconds)
    {
        if (Input.Length < count)
        {
            Input = new Visit[count];
            Output = new Grant[count];
        }
        _count = count;
        _zoneCount = zones;
        _seconds = seconds;
    }

    private void Run()
    {
        for (int i = 0; i < _count; ++i)
        {
            ref readonly var row = ref Input[i];
            Output[i] = default;
            if (!row.Eligible) continue;
            for (int j = 0; j < _zoneCount; ++j)
            {
                ref readonly var zone = ref Zones[j];
                if (row.Team != zone.Team || row.Position.DistanceSquaredTo(zone.Center) >= zone.RadiusSquared) continue;
                double next = row.Idle + _seconds;
                Output[i] = new(next, Math.Max(0, next - 2) - Math.Max(0, row.Idle - 2));
                break;
            }
        }
    }
}
