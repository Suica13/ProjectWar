using Godot;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// The adapter samples role and transport once. A client never advances the
// authority's clocks. Locally predicted fire still runs while awaiting a remote
// command, but must not integrate across reconnect snapshots.
public partial class WarBattleSimulation
{
    private static readonly StringName Radar = "radar", Scan = "scan", Pending = "pending_scan",
        Fog = "fog_of_war", Refresh = "refresh", Ended = "ended", Suspended = "suspended",
        Carriers = "carrier_defense", Batteries = "ground_defense", Wrecks = "wrecks", Loss = "ship_loss",
        Tick = "tick", Listener = "_listener_update", Owners = "owners", Playing = "phase",
        Initialized = "initialized", ClientStep = "step_client", UpdateFocus = "update_focus";

    public long tick_world(Node world, double delta, RefCounted spatial, WarBattleGrid grid,
        GDictionary commands, GodotObject? network, GodotObject? sector, GodotObject melee,
        GodotObject projectiles, GDictionary jobs, int decisionLimit, bool render, GDictionary profile, bool reconnecting)
    {
        var radar = world.Get(Radar).AsGodotObject();
        if (radar.Get(Pending).AsBool()) radar.Call(Scan, world);
        bool ended = world.Get(Ended).AsBool();
        if (!ended) world.Get(Fog).AsGodotObject()?.Call(Refresh, world, delta);
        bool authority = world.Get(IsAuthority).AsBool(), suspended = world.Get(Suspended).AsBool();
        if (authority && !suspended)
        {
            var losses = world.Get(Loss).AsGodotObject();
            using var wrecks = losses.Get(Wrecks).AsGodotArray();
            if (wrecks.Count != 0) losses.Call(Tick, world, delta);
        }
        if (!suspended && !ended)
        {
            world.Get(Carriers).AsGodotObject()?.Call(Tick, delta);
            if (!world.Get(Ended).AsBool()) world.Get(Batteries).AsGodotObject()?.Call(Tick, delta);
            ended = world.Get(Ended).AsBool();
            if (render && !ended) world.Call(Listener, delta);
        }
        if (ended) return -1;
        var owners = network?.Get(Owners).AsGodotObject();
        if (authority)
        {
            if (suspended) return -1;
            return Advance(world, delta, spatial, grid, commands, owners, sector, melee, projectiles, jobs,
                decisionLimit, render, profile);
        }

        if (!suspended)
        {
            world.Get(Strategic).AsGodotObject()?.Call(UpdateFocus);
            if (network != null && owners != null && owners.Get(Initialized).AsBool() &&
                network.Get(Playing).AsString() == "playing")
            {
                var unit = world.Get(Player).AsGodotObject().Get(StateHandle).As<WarUnitState>();
                if (unit.hp > 0)
                {
                    predict(world, unit, delta, commands, sector);
                    melee.Call(ClientStep, delta);
                }
            }
        }
        if (network != null && !reconnecting) projectiles.Call(Step, delta);
        return -1;
    }
}
