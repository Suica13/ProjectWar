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
        internal static readonly StringName Aim = "_aim_and_place", Skill = "_movement_skill", Equip = "_select_equipment";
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

    public void apply_controls(Node world, GDictionary input, GDictionary idle)
    {
        if (!accept_steering(input, Motor.Vehicle)) return;
        if (_terrain != null || input.ContainsKey(Interaction.Build))
            world.Call(Interaction.Aim, Body, input);
        read_actions(input, Motor.Pilot);
        if ((order_tackle || Pressed(input, Interaction.Evade)) && world.Call(Interaction.Skill, Body, input).AsBool())
            return;
        if (order_move.LengthSquared() > 0.0001 || order_fire || order_secondary || order_boost)
        {
            idle[actor_id] = 0.0;
            supplying = false;
            Weapons.supply_elapsed = 0.0;
        }
        if (ChangesEquipment(input, slot)) world.Call(Interaction.Equip, Body, input);
    }
}

public partial class WarBattleSimulation
{
    private static readonly StringName Idle = "supply_idle";
    public long buffered_orders { get; private set; }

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
            seat.apply_controls(world, input, idle);
        }
        commands.Remove(id);
        ++buffered_orders;
        return false;
    }
}
