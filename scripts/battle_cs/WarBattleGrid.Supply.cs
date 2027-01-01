using Godot;
using System;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarBattleGrid
{
    private static readonly StringName DefendingSupply = "defending_supply", GrantReserves = "_supply_reserves";
    private readonly record struct SupplyZone(int Team, Vector2 Center, double RadiusSquared);
    private SupplyZone[] _supply = new SupplyZone[16];

    private int ReadSupplyZones(GDictionary zones)
    {
        int count = 0;
        foreach (var pair in zones)
        {
            int team = pair.Key.AsInt32();
            using var list = pair.Value.AsGodotArray();
            int n = list.Count;
            if (count + n > _supply.Length)
                Array.Resize(ref _supply, Math.Max(count + n, 2 * _supply.Length));
            for (int i = 0; i < n; ++i)
            {
                using var entry = list[i];
                using var zone = entry.AsGodotDictionary();
                _supply[count++] = new SupplyZone(team, zone["center"].AsVector2(), zone["range_squared"].AsDouble());
            }
        }
        return count;
    }

    private bool CanSupply(WarUnitState unit, int count, GodotObject ai)
    {
        if (unit.parked_by >= 0 || unit.awaiting_deployment || unit.hp <= 0 ||
            unit.entry_remaining > 0 || unit.stun_remaining > 0 || unit.order_move.LengthSquared() >= 0.0001 ||
            unit.order_fire || unit.order_secondary || unit.boosting || count == 0 ||
            unit.Body.Velocity.LengthSquared() >= 4 || unit.Weapons.attacking)
            return false;
        var p = unit.Body.Position;
        for (int i = 0; i < count; ++i)
        {
            ref readonly var zone = ref _supply[i];
            if (zone.Team == unit.team && p.DistanceSquaredTo(zone.Center) < zone.RadiusSquared)
                return !ai.Call(DefendingSupply, unit.Body).AsBool();
        }
        return false;
    }

    // Objective ticks may run on a subset or a replaced seat before spatial
    // rebuild. Always consume the caller's order and live interruption clock.
    public void step_supply(GArray actors, GDictionary zones, GDictionary idleSeconds,
        GodotObject ai, Node world, double delta)
    {
        int count = ReadSupplyZones(zones);
        int n = actors.Count;
        for (int i = 0; i < n; ++i)
        {
            using var item = actors[i];
            var actor = item.AsGodotObject();
            var unit = i < Units.Length && actor == Units[i] ? Seats[i] : actor.Get(State).As<WarUnitState>();
            int id = unit.actor_id;
            if (!CanSupply(unit, count, ai))
            {
                idleSeconds[id] = 0.0;
                unit.supplying = false;
                unit.Weapons.supply_elapsed = 0;
                continue;
            }
            double previous = idleSeconds.TryGetValue(id, out var value) ? value.AsDouble() : 0;
            double next = previous + delta;
            idleSeconds[id] = next;
            unit.supplying = next >= 2;
            double active = Math.Max(0, next - 2) - Math.Max(0, previous - 2);
            if (active <= 0) continue;
            double cap = unit.maximum_hp;
            unit.hp = Math.Min(cap, unit.hp + cap * 0.05 * active);
            world.Call(GrantReserves, actor, active);
        }
    }
}
