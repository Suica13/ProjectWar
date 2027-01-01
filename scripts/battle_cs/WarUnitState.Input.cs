using System;
using Godot;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// Human commands arrive in the existing network format. AI writes the same
// fields directly. The scene resolves interactions between steering and fire.
public partial class WarUnitState
{
    public Vector2 order_move { get => _data.order_move[_row]; set => Set(ref _data.order_move[_row], value, Key.order_move); }
    public Vector2 order_aim { get => Data.order_aim; set => Set(ref Data.order_aim, value, Key.order_aim); }
    public Vector2 order_target { get => _data.order_target[_row]; set => Set(ref _data.order_target[_row], value, Key.order_target); }
    public double order_zoom { get => Data.order_zoom; set => Set(ref Data.order_zoom, value, Key.order_zoom); }
    public bool drive_axes { get => Data.drive_axes; set => Set(ref Data.drive_axes, value, Key.drive_axes); }
    public bool order_boost { get => _data.order_boost[_row]; set => Set(ref _data.order_boost[_row], value, Key.order_boost); }
    public bool order_guard { get => _data.order_guard[_row]; set => Set(ref _data.order_guard[_row], value, Key.order_guard); }
    public bool order_tackle { get => Data.order_tackle; set => Set(ref Data.order_tackle, value, Key.order_tackle); }
    public bool order_scoped { get => Data.order_scoped; set => Set(ref Data.order_scoped, value, Key.order_scoped); }
    public bool order_fire { get => _data.order_fire[_row]; set => Set(ref _data.order_fire[_row], value, Key.order_fire); }
    public bool order_secondary { get => _data.order_secondary[_row]; set => Set(ref _data.order_secondary[_row], value, Key.order_secondary); }
    public bool order_system { get => Data.order_system; set => Set(ref Data.order_system, value, Key.order_system); }
    public bool order_boost_system { get => Data.order_boost_system; set => Set(ref Data.order_boost_system, value, Key.order_boost_system); }
    public bool order_flight { get => Data.order_flight; set => Set(ref Data.order_flight, value, Key.order_flight); }
    public bool order_transform { get => Data.order_transform; set => Set(ref Data.order_transform, value, Key.order_transform); }

    // Wire keys remain strings. Allocate each native string only once.
    private static class Button
    {
        internal static readonly Variant aim = "aim";
        internal static readonly Variant aim_zoom = "aim_zoom";
        internal static readonly Variant boost = "boost";
        internal static readonly Variant boost_system = "boost_system";
        internal static readonly Variant drive_axes = "drive_axes";
        internal static readonly Variant fire = "fire";
        internal static readonly Variant flight = "flight";
        internal static readonly Variant guard = "guard";
        internal static readonly Variant move = "move";
        internal static readonly Variant scoped = "scoped";
        internal static readonly Variant secondary = "secondary";
        internal static readonly Variant stick_boost = "stick_boost";
        internal static readonly Variant system = "system";
        internal static readonly Variant tackle = "tackle";
        internal static readonly Variant target = "target";
        internal static readonly Variant transform = "transform";
    }

    private static bool Pressed(GDictionary command, in Variant key) =>
        command.TryGetValue(key, out var flag) && flag.VariantType == Variant.Type.Bool && flag.AsBool();

    private static readonly StringName CancelRecall = "cancel_emergency_return";

    // Interactions that replace a pilot or loadout run before this gate.
    // The accepted aim must already be available to placement and terrain
    // sampling, before the trigger buttons and weapon selection are applied.
    public bool accept_steering(GDictionary command, bool vehicle)
    {
        if (awaiting_deployment) return false;
        if (emergency_return_remaining >= 0)
        {
            if ((command.TryGetValue(Button.move, out var m) && m.AsVector2().LengthSquared() > 0.0001)
                || Pressed(command, Button.fire) || Pressed(command, Button.secondary) ||
                Pressed(command, Button.boost) || Pressed(command, Button.tackle))
                Body.Call(CancelRecall);
            if (emergency_return_remaining >= 0)
            {
                order_move = default;
                order_aim = Vector2.FromAngle((float)Body.Get(RecallFacing).AsDouble());
                order_target = Body.Position + order_aim * 1000;
                order_fire = order_secondary = order_boost = order_guard = order_tackle = false;
                return false;
            }
        }
        if (Weapons.blocked(Weapons.special_stage.Count > 0 || clash.Count > 0, Weapons.HasJobs) ||
            tackle_remaining > 0)
        {
            order_move = default;
            order_boost = order_guard = order_secondary = order_system = false;
            order_boost_system = order_flight = order_transform = false;
            order_fire = clash.Count > 0 && tackle_remaining <= 0 && Pressed(command, Button.fire);
            return false;
        }
        read_steering(command, Body.Position, vehicle);
        return true;
    }

    public void read_steering(GDictionary command, Vector2 origin, bool vehicle)
    {
        var move = command.TryGetValue(Button.move, out var m) ? m.AsVector2() : Vector2.Zero;
        var aim = command.TryGetValue(Button.aim, out var a) ? a.AsVector2() : Vector2.FromAngle((float)facing);
        drive_axes = vehicle && Pressed(command, Button.drive_axes);
        if (!move.IsFinite()) move = default;
        // Vehicles have independent throttle and steering.
        order_move = drive_axes ? move.Clamp(-Vector2.One, Vector2.One) : move.LimitLength();
        order_aim = aim.IsFinite() ? aim.Normalized() : Vector2.Right;
        order_target = command.TryGetValue(Button.target, out var target) ? target.AsVector2() : origin + order_aim * 1000;
    }

    public void read_actions(GDictionary command, bool pilot)
    {
        order_zoom = Math.Clamp(command.TryGetValue(Button.aim_zoom, out var z) ? z.AsDouble() : 0.5, 0.1, 3);
        order_scoped = Pressed(command, Button.scoped);
        order_fire = Pressed(command, Button.fire);
        order_secondary = Pressed(command, Button.secondary);
        order_system = Pressed(command, Button.system);
        order_boost_system = Pressed(command, Button.boost_system);
        order_flight = Pressed(command, Button.flight);
        order_tackle = Pressed(command, Button.tackle);
        order_transform = Pressed(command, Button.transform);
        order_guard = !pilot && Pressed(command, Button.guard);
        order_boost = Pressed(command, Button.boost) &&
            (is_player || owner_peer != 0 || order_move.LengthSquared() > 0.04);
        if (order_boost && Pressed(command, Button.stick_boost)) hold_stick_boost();
    }

    public bool prevents_idle(Vector2 previousAim, Vector2 previousTarget, double tool)
    {
        if (order_move != default || order_fire || order_secondary || order_guard || order_scoped ||
            order_boost || order_tackle || order_system || order_flight || order_transform || tool >= 0)
            return true;
        return previousAim.IsFinite() && (previousAim.DistanceSquaredTo(order_aim) > 0.000001 ||
            previousTarget.DistanceSquaredTo(order_target) > 0.25);
    }
}
