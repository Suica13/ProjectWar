using System;
using Godot;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// The recall channels share controls, interruption rules and the replicated
// clock. Only depot work immobilizes an already moving chassis.
public partial class WarUnitState
{
    public double recall_facing { get; set; }
    public string recall_destination { get; set; } = "";

    public bool may_recall(bool pilot) => !pilot && mount_info.Count == 0 && !flying &&
        !(_canFly && is_airborne()) && parked_by < 0 && emergency_return_remaining < 0 &&
        hp > 0 && !awaiting_deployment && entry_remaining <= 0 && stun_remaining <= 0 &&
        clash.Count == 0 && tackle_remaining <= 0 && !Weapons.attacking && !ActionLocked;

    public bool depot_repair(string prefix) => emergency_return_remaining >= 0 &&
        recall_destination.StartsWith(prefix, StringComparison.Ordinal);

    public bool start_recall(bool pilot, string destination)
    {
        if (destination.Length == 0 || !may_recall(pilot)) return false;
        recall_destination = destination;
        emergency_return_remaining = 10;
        recall_facing = facing;
        return true;
    }

    // The actor has played the start pose before the old input is released.
    public void release_recall_input(bool repair)
    {
        if (repair)
        {
            Body.Velocity = Vector2.Zero;
            order_guard = order_tackle = order_scoped = false;
            order_system = order_flight = order_transform = false;
        }
        order_move = default;
        order_fire = order_secondary = order_boost = false;
    }

    public bool stop_recall()
    {
        if (emergency_return_remaining < 0) return false;
        ClearReturn();
        return true;
    }

    private void ClearReturn()
    {
        recall_destination = "";
        emergency_return_ready = false;
        emergency_return_remaining = -1;
    }

    public void restore_life(bool space, double initialHeight, double durability, double shield)
    {
        ClearReturn();
        environment_visual_height = double.NaN;
        Body.Velocity = Vector2.Zero;
        drive_axes = false;
        order_move = default;
        order_aim = Vector2.FromAngle((float)facing);
        order_target = Body.Position;
        order_fire = order_secondary = order_boost = order_guard = order_tackle = false;
        order_system = order_boost_system = order_flight = order_transform = order_scoped = false;
        boosting = guarding = false;
        route_points = [];
        path_refresh = 0;
        supplying = cliff_fall = submerged = over_water = false;
        vertical_speed = 0;
        in_space = space;
        elevation = landing_peak = initialHeight;
        entry_remaining = death_age = 0;
        water_shader_depth = 0;
        exploded = false;
        hp = durability;
        shield_hp = shield;
        heat = boost_heat = cooldown = reload_remaining = respawn_remaining = 0;
        overheated = boost_exhausted = false;
        dp = stun_remaining = burn_remaining = 0;
        invulnerable = 3;
    }

    public void reset_contacts()
    {
        turret_angles.Clear();
        clash.Clear();
        knockback = default;
        tackle_remaining = tackle_cooldown = 0;
    }

    public void reset_drive(bool ejection)
    {
        _motor.boost_held = false;
        _motor.boost_age = _motor.boost_cooldown = _motor.boost_initial_speed = 0;
        _motor.boost_impulse_pending = false;
        protection = dp_delay = burn_tick = 0;
        knocked_down = false;
        if (!ejection)
        {
            _motor.foot_clock = 0;
            return;
        }
        // A released craft keeps the sortie and position, never the burn
        // or heat of the discarded hull and never a fresh spawn shield.
        burn_remaining = dp = boost_heat = 0;
        boost_exhausted = boosting = order_scoped = order_guard = false;
    }

    public void begin_loss()
    {
        death_age = 0;
        exploded = false;
        hp = Math.Min(hp, 0);
        invulnerable = 0;
    }

    public void disarm_loss()
    {
        Weapons.interrupt_artillery();
        Weapons.clear_pending();
        Weapons.combo = -1;
        guarding = boosting = false;
        tackle_remaining = 0;
        respawn_remaining = 10;
    }

    public bool immediate_loss(bool ship) => hp <= -maximum_hp * 0.25 && !ship;

    public int spawn_slot(bool pilot, Variant main, Variant weapons)
    {
        if (pilot) return 0;
        using var indices = main.AsGodotArray();
        using var choices = weapons.AsGodotArray();
        // HUD position two is independent of the library slot index.
        for (int i = Math.Min(2, indices.Count) - 1; i >= 0; --i)
        {
            int k = indices[i].AsInt32();
            if ((uint)k >= choices.Count) continue;
            using var row = choices[k];
            using var w = row.AsGodotDictionary();
            if (Label(w, "id") is "" or "none" || Enabled(w, "placeholder") ||
                Enabled(w, "disabled") || Enabled(w, "binding_unavailable")) continue;
            return k;
        }
        return 0;
    }

    public GDictionary form_loadout(GDictionary config, bool value)
    {
        var next = config.Duplicate();
        next["transformed"] = value;
        if (in_space && _canFly && value) next["flight_weapons"] = true;
        else next.Remove("flight_weapons");
        return next;
    }
}
