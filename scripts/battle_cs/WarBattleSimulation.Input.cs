using System;
using Godot;
using GDictionary = Godot.Collections.Dictionary;


namespace ProjectWar.Battle;

public partial class WarMotorKernel
{
    internal bool Vehicle => _vehicle;
    internal bool Pilot { get; private set; }
}

public partial class WarUnitState
{
    private static class Interaction
    {
        internal static readonly Variant Pilot = "pilot", Return = "return_destination",
            Interact = "interact", Build = "build_kind", Evade = "evade", Main = "slot",
            Sub = "secondary_slot", Cycle = "cycle_secondary", Reload = "reload", Artillery = "artillery_slot";
        internal static readonly StringName EvadeAction = "try_evade", Tackle = "try_tackle",
            Melee = "melee_system", Place = "place", Engineering = "engineering",
            Actors = "actors", Altitude = "aim_altitude", Kernel = "state_kernel", Online = "network";
    }

    public bool is_airborne() => !in_space && (mount_info.Count != 0 || flying ||
        (elevation > 15 && !cliff_fall) || (Motor.Flies && stun_remaining <= 0));

    private void SetAimHeight(Node world, GDictionary command)
    {
        double height = double.PositiveInfinity;
        if (command.TryGetValue(BattleKey.AimActor, out var index) && index.AsInt32() >= 0)
        {
            using var actors = world.Get(Interaction.Actors).AsGodotArray();
            int id = index.AsInt32();
            if (id < actors.Count)
            {
                var other = actors[id].AsGodotObject().Get(Interaction.Kernel).As<WarUnitState>();
                if (other.hp > 0 && !other.awaiting_deployment && other.team != team)
                    height = other.is_airborne() ? _surface.HighAir : _surface.Ground(other.Body.Position);
            }
        }
        Body.Set(Interaction.Altitude, height);
    }


    // Only commands that can immediately mutate the scene have to be
    // fenced before consuming input. The input gate, steering and buttons
    // below are shared by players, AI, tests and client prediction.
    private static bool ChangesEquipment(GDictionary input, int current) =>
        (input.TryGetValue(Interaction.Main, out var selected) && selected.AsInt32() != current) ||
        input.ContainsKey(Interaction.Sub) || input.ContainsKey(Interaction.Artillery) ||
        Pressed(input, Interaction.Cycle) || Pressed(input, Interaction.Reload);

    internal bool SceneCommand(GDictionary input) =>
        carrying || emergency_return_remaining >= 0 || Weapons.HasJobs || _terrain != null ||
        input.ContainsKey(Interaction.Pilot) || input.ContainsKey(Interaction.Return) ||
        Pressed(input, Interaction.Interact) || input.ContainsKey(Interaction.Build) ||
        Pressed(input, Interaction.Evade) || Pressed(input, Button.tackle) ||
        ChangesEquipment(input, slot);

    internal void ApplyControls(Node world, GDictionary input, GDictionary idle)
    {
        if (!accept_steering(input, Motor.Vehicle)) return;
        if (_terrain != null) SetAimHeight(world, input);
        if (input.TryGetValue(Interaction.Build, out var build))
        {
            input.TryGetValue(BattleKey.BuildPoint, out var point);
            world.Get(Interaction.Engineering).AsGodotObject().Call(Interaction.Place, Body, build, point);
        }
        read_actions(input, Motor.Pilot);
        if (Pressed(input, Interaction.Evade)) _actionNode.Call(Interaction.EvadeAction);
        if (order_tackle && world.Get(Interaction.Melee).AsGodotObject().Call(Interaction.Tackle, Body).AsBool()) return;
        if (order_move.LengthSquared() > 0.0001 || order_fire || order_secondary || order_boost)
        {
            idle[actor_id] = 0.0;
            supplying = false;
            Weapons.supply_elapsed = 0.0;
        }
        if (ChangesEquipment(input, slot)) Weapons.Equip(input, world.Get(Interaction.Online).VariantType != Variant.Type.Nil);
    }
}

public partial class WarWeaponController
{
    private static readonly StringName ModelField = "model";

    internal void Equip(GDictionary input, bool online)
    {
        using var model = _actor.Get(ModelField).AsGodotDictionary();
        if (input.TryGetValue(BattleKey.Slot, out var requested) && _slots.Length != 0)
        {
            int slot = Math.Clamp(requested.AsInt32(), 0, _slots.Length - 1);
            if (_state.slot != slot)
            {
                using var main = online ? model[BattleKey.MainSlots].AsGodotArray() : null;
                if (main == null || main.Contains(slot)) choose_slot(slot, false);
            }
        }
        if (input.TryGetValue(BattleKey.ArtillerySlot, out var artillery))
        {
            using var primary = model[BattleKey.MainSlots].AsGodotArray();
            using var slots = model[BattleKey.SecondarySlots].AsGodotArray();
            request_artillery(artillery.AsInt32(), _state.order_target, primary, slots);
        }
        bool specific = input.TryGetValue(BattleKey.SecondarySlot, out var secondary);
        if (specific || (input.TryGetValue(BattleKey.CycleSecondary, out var cycle) && cycle.AsBool()))
        {
            using var choices = model[BattleKey.SecondarySlots].AsGodotArray();
            if (!specific) cycle_secondary(choices);
            else if (choices.Contains(secondary.AsInt32())) choose_slot(secondary.AsInt32(), true);
        }
        if (input.TryGetValue(BattleKey.Reload, out var reload) && reload.AsBool())
        {
            int index = input.TryGetValue(BattleKey.ReloadSecondary, out var sub) && sub.AsBool() ? _state.secondary_slot : _state.slot;
            if (index >= 0) reload_weapon(index);
        }
    }
}

public partial class WarBattleSimulation
{
    private static readonly StringName Idle = "supply_idle", Pilots = "pilots", Transfer = "transfer",
        Interact = "interact", BeginRecall = "_begin_emergency_return", IsAuthority = "is_authority", Handle = "handle";
    public long buffered_orders { get; private set; }

    // A transfer may replace the controlled actor. Do not submit the same
    // input to both the outgoing and the incoming seat.
    public void dispatch(Node world, WarUnitState seat, GDictionary input, GDictionary idle)
    {
        if (seat.exit_remaining > 0 || seat.parked_by >= 0 || seat.Rig.attack_clip == "EnterPilot") return;
        bool interact = input.TryGetValue(BattleKey.Interact, out var action) && action.AsBool();
        using var filtered = (seat.carrying || interact) && world.Get(Strategic).AsGodotObject() is { } cargo
            ? cargo.Call(Handle, seat.Body, input).AsGodotDictionary() : null;
        var command = filtered ?? input;
        if (command.TryGetValue(BattleKey.Pilot, out var pilot) && world.Get(IsAuthority).AsBool())
        {
            int target = command.TryGetValue(BattleKey.BoardTarget, out var id) ? id.AsInt32() : -1;
            if (world.Get(Pilots).AsGodotObject().Call(Transfer, world, seat.Body, pilot.AsString() == "board", target).AsBool()) return;
        }
        if (command.TryGetValue(BattleKey.ReturnDestination, out var destination))
        {
            world.Call(BeginRecall, seat.Body, destination.AsString());
            return;
        }
        if (command.TryGetValue(BattleKey.Interact, out var request) && request.AsBool()) world.Call(Interact, seat.Body);
        seat.ApplyControls(world, command, idle);
    }


    // The caller has already checked pending lifecycle, movement and ownership
    // changes. Consume ordinary AI intentions in the input phase so changing
    // aim does not drain the movement and weapon batches.
    private bool NeedsScene(Node world, WarUnitState seat, GDictionary commands, GDictionary idle)
    {
        int id = seat.actor_id;
        if (!commands.TryGetValue(id, out var packet)) return false;
        using (packet)
        using (var input = packet.AsGodotDictionary())
        {
            if (seat.SceneCommand(input)) return true;
            seat.ApplyControls(world, input, idle);
        }
        commands.Remove(id);
        ++buffered_orders;
        return false;
    }
}
