using System;
using Godot;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarBattleSimulation
{
    private static readonly StringName Engineering = "engineering", Equipment = "equipped", RemoteOwner = "remote",
        ToolStep = "step_actor", Cargo = "cargo", PredictInput = "predict_input", Formations = "ai_formations",
        Flights = "reinforcements", Economy = "economy", SlotsAllowed = "permits", RespawnSite = "_ai_respawn_point",
        Transport = "launch_reinforcement", AiLanding = "_respawn_ai", Spawn = "deployment_position",
        Landing = "reinforcement_landing", Arrived = "reinforcement_arrived", Net = "network",
        Complete = "complete_spawn", SpawnIndex = "spawn_index", Army = "actors", Player = "player";

    private static bool PrepareOwner(Node world, WarUnitState unit, double delta, GodotObject? owners, bool job, bool prediction)
    {
        var body = unit.Body;
        if (prediction && unit.carrying) body.Get(Cargo).AsGodotObject()?.Call(PredictInput, delta);
        bool remote = owners != null && owners.Call(RemoteOwner, body).AsBool();
        var engineering = world.Get(Engineering).AsGodotObject();
        if (job || unit.tool_motion >= 0 || engineering.Call(Equipment, body).AsBool())
            engineering.Call(ToolStep, body, delta, remote);
        return remote;
    }

    // Transport requests are removed before notifying the network. Arrival
    // never rechecks point ownership; a lost point cannot cancel a flight.
    public void land_due(Node world, GDictionary routes)
    {
        if (routes.Count == 0) return;
        using var actors = world.Get(Army).AsGodotArray();
        using var groups = world.Get(Formations).AsGodotDictionary();
        using var keys = (GArray)routes.Keys;
        foreach (var id in keys)
        {
            if (!routes.TryGetValue(id, out var item)) continue;
            using var route = item.AsGodotDictionary();
            if (elapsed < route["start"].AsDouble() + route["duration"].AsDouble()) continue;
            routes.Remove(id);
            var actor = actors[id.AsInt32()].As<Node2D>();
            var unit = actor.Get(StateHandle).As<WarUnitState>();
            var landing = world.Call(Landing, actor.Get(SpawnIndex), route);
            if (unit.owner_peer > 0 && world.Get(Net).AsGodotObject() is { } net)
                net.Call(Complete, actor, route["slot"].AsInt32(), landing);
            else if (actor == world.Get(Player).AsGodotObject()) world.EmitSignal(Arrived, route);
            else if (groups.ContainsKey(id)) world.Call(AiLanding, actor, route["slot"].AsInt32(), landing);
        }
    }

    private void RedeploySeat(Node world, WarUnitState unit, GodotObject? sector)
    {
        if (world.Get(Operation).VariantType != Variant.Type.Nil) return;
        int id = unit.actor_id;
        using var formations = world.Get(Formations).AsGodotDictionary();
        if (!formations.TryGetValue(id, out var selected)) return;
        using var routes = world.Get(Flights).AsGodotDictionary();
        if (routes.ContainsKey(id)) return;
        using var accounts = world.Get(Economy).AsGodotObject().Get("accounts").AsGodotDictionary();
        if (accounts.ContainsKey(id)) return;
        using var group = selected.AsGodotDictionary();
        using var slots = group["slots"].AsGodotArray();
        using var ready = group["ready"].AsGodotArray();
        int size = Math.Min(slots.Count, ready.Count), active = group["active"].AsInt32();
        for (int offset = 1; offset <= size; ++offset)
        {
            int slot = (active + offset) % size;
            using var config = slots[slot].AsGodotDictionary();
            if (config.Count == 0 || ready[slot].AsDouble() > elapsed ||
                sector != null && !sector.Call(SlotsAllowed, config).AsBool()) continue;
            using var destination = world.Call(RespawnSite, unit.Body).AsGodotDictionary();
            if (destination.Count == 0) return;
            if (!world.Call(Transport, unit.Body, destination, slot).AsBool())
            {
                var pos = world.Call(Spawn, unit.team, unit.Body.Get(SpawnIndex), destination);
                world.Call(AiLanding, unit.Body, slot, pos);
            }
            return;
        }
    }
}
