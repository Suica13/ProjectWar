using Godot;
using System;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarBattleGrid
{
    private static readonly StringName DefendingSupply = "defending_supply", GrantReserves = "_supply_reserves";
    private WarUnitState[] _visitors = [];

    private int ReadSupplyZones(GDictionary zones)
    {
        int count = 0;
        ref var buffer = ref Simulation.Supply.Zones;
        foreach (var pair in zones)
        {
            int team = pair.Key.AsInt32();
            using var list = pair.Value.AsGodotArray();
            int n = list.Count;
            if (count + n > buffer.Length) Array.Resize(ref buffer, Math.Max(count + n, 2 * buffer.Length));
            for (int i = 0; i < n; ++i)
            {
                using var entry = list[i];
                using var zone = entry.AsGodotDictionary();
                buffer[count++] = new(team, zone["center"].AsVector2(), zone["range_squared"].AsDouble());
            }
        }
        return count;
    }

    internal int CollectDepots(GDictionary depots, double reach)
    {
        var pass = Simulation.Supply;
        pass.ReserveZones(depots.Count);
        int count = 0;
        foreach (var pair in depots)
        {
            using var site = pair.Value.AsGodotDictionary();
            if (!site["online"].AsBool() || site["hp"].AsDouble() <= 0) continue;
            pass.Zones[count++] = new(site["owner"].AsInt32(), site["body"].As<Node2D>().Position, reach * reach);
        }
        return count;
    }

    public void depot_zones(GDictionary depots, double reach, GDictionary zones)
    {
        int count = CollectDepots(depots, reach);
        for (int i = 0; i < count; ++i)
        {
            var row = Simulation.Supply.Zones[i];
            using var list = zones.TryGetValue(row.Team, out var group) ? group.AsGodotArray() : new GArray();
            list.Add(new GDictionary { ["center"] = row.Center, ["range_squared"] = row.RadiusSquared });
            zones[row.Team] = list;
        }
    }

    public void step_supply(GArray actors, GDictionary zones, GDictionary idleSeconds, GodotObject ai,
        Node world, double delta) => GrantSupply(actors, ReadSupplyZones(zones), idleSeconds, ai, world, delta);

    // A change of pilot can precede a spatial rebuild. Use the submitted
    // actor array for this pulse, preserving its order and interruption state.
    internal void GrantSupply(GArray actors, int count, GDictionary idleSeconds,
        GodotObject ai, Node world, double delta)
    {
        int n = actors.Count;
        var pass = Simulation.Supply;
        pass.Begin(n, count, delta);
        if (_visitors.Length < n) _visitors = new WarUnitState[n];
        try
        {
            for (int i = 0; i < n; ++i)
            {
                using var item = actors[i];
                var actor = item.AsGodotObject();
                var unit = _visitors[i] = i < Units.Length && actor == Units[i] ? Seats[i] : actor.Get(State).As<WarUnitState>();
                bool idle = count > 0 && unit.parked_by < 0 && !unit.awaiting_deployment && unit.hp > 0 &&
                    unit.entry_remaining <= 0 && unit.stun_remaining <= 0 && unit.order_move.LengthSquared() < 0.0001 &&
                    !unit.order_fire && !unit.order_secondary && !unit.boosting && !unit.Weapons.attacking &&
                    unit.Body.Velocity.LengthSquared() < 4;
                double previous = idle && idleSeconds.TryGetValue(unit.actor_id, out var value) ? value.AsDouble() : 0;
                pass.Input[i] = new(unit.team, idle ? unit.Body.Position : default, previous, idle);
            }
            Worker.Run(pass.Step);
            for (int i = 0; i < n; ++i)
            {
                var unit = _visitors[i];
                var result = pass.Output[i];
                if (result.Idle > 0 && ai.Call(DefendingSupply, unit.Body).AsBool()) result = default;
                idleSeconds[unit.actor_id] = result.Idle;
                unit.supplying = result.Ready;
                if (result.Idle == 0) unit.Weapons.supply_elapsed = 0;
                if (result.Active <= 0) continue;
                double cap = unit.maximum_hp;
                unit.hp = Math.Min(cap, unit.hp + cap * 0.05 * result.Active);
                world.Call(GrantReserves, unit.Body, result.Active);
            }
        }
        finally { Array.Clear(_visitors, 0, n); }
    }
}
