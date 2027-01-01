using Godot;
using System;

namespace ProjectWar.Battle;

// The active battle has one contiguous array per frequently scanned value.
// Sparse configuration and exceptional states stay together. A preview owns
// one slot and uses the exact same accessors as a full roster.
internal sealed class UnitColumns(int count)
{
    internal readonly UnitRow[] Other = new UnitRow[count];
    internal readonly double[] hp = new double[count];
    internal readonly double[] entry_remaining = new double[count];
    internal readonly double[] tackle_remaining = new double[count];
    internal readonly double[] tackle_cooldown = new double[count];
    internal readonly double[] sim_time = new double[count];
    internal readonly double[] flash = new double[count];
    internal readonly double[] invulnerable = new double[count];
    internal readonly double[] facing = new double[count];
    internal readonly double[] boost_heat = new double[count];
    internal readonly double[] dp = new double[count];
    internal readonly double[] stun_remaining = new double[count];
    internal readonly double[] shield_hp = new double[count];
    internal readonly double[] path_refresh = new double[count];
    internal readonly Vector2[] order_move = new Vector2[count];
    internal readonly Vector2[] order_target = new Vector2[count];
    internal readonly long[] owner_peer = new long[count];
    internal readonly int[] team = new int[count];
    internal readonly int[] actor_id = new int[count];
    internal readonly bool[] awaiting_deployment = new bool[count];
    internal readonly bool[] exploded = new bool[count];
    internal readonly bool[] is_player = new bool[count];
    internal readonly bool[] order_boost = new bool[count];
    internal readonly bool[] order_guard = new bool[count];
    internal readonly bool[] order_fire = new bool[count];
    internal readonly bool[] order_secondary = new bool[count];

    internal void Copy(int dst, UnitColumns old, int src)
    {
        Other[dst] = old.Other[src];
        hp[dst] = old.hp[src];
        entry_remaining[dst] = old.entry_remaining[src];
        tackle_remaining[dst] = old.tackle_remaining[src];
        tackle_cooldown[dst] = old.tackle_cooldown[src];
        sim_time[dst] = old.sim_time[src];
        flash[dst] = old.flash[src];
        invulnerable[dst] = old.invulnerable[src];
        facing[dst] = old.facing[src];
        boost_heat[dst] = old.boost_heat[src];
        dp[dst] = old.dp[src];
        stun_remaining[dst] = old.stun_remaining[src];
        shield_hp[dst] = old.shield_hp[src];
        path_refresh[dst] = old.path_refresh[src];
        order_move[dst] = old.order_move[src];
        order_target[dst] = old.order_target[src];
        owner_peer[dst] = old.owner_peer[src];
        team[dst] = old.team[src];
        actor_id[dst] = old.actor_id[src];
        awaiting_deployment[dst] = old.awaiting_deployment[src];
        exploded[dst] = old.exploded[src];
        is_player[dst] = old.is_player[src];
        order_boost[dst] = old.order_boost[src];
        order_guard[dst] = old.order_guard[src];
        order_fire[dst] = old.order_fire[src];
        order_secondary[dst] = old.order_secondary[src];
    }
}

internal struct UnitRow
{
    public double death_age, respawn_remaining, protection, dp_delay, burn_tick, detonation_remaining;
    public bool knocked_down, has_actions, active_system, has_ejection;
    public string charging_id;
    public double exit_remaining, emergency_return_remaining, burn_remaining, fog_visibility, order_zoom;
    public double skill_age, skill_remaining, skill_cooldown, skill_charge, form_cooldown;
    public double evasion, evade_until, elevation, tackle_direction;
    public Vector2 order_aim, knockback;
    public int parked_by, slot, secondary_slot;
    public bool boosting, boost_exhausted, guarding, variable_terrain, presentation_active;
    public bool drive_axes, order_tackle, order_scoped, order_system, order_boost_system;
    public bool order_flight, order_transform, skill_held, flight_held, transform_held;
    public bool boost_held, flying, transformed, in_space, submerged;

    public static UnitRow Initial => new()
    {
        charging_id = "",
        detonation_remaining = -1,
        emergency_return_remaining = -1,
        variable_terrain = true,
        parked_by = -1,
        fog_visibility = 1,
        presentation_active = true,
        order_aim = Vector2.Right,
        order_zoom = 0.5,
        evade_until = -1,
        elevation = 1.0,
        slot = 1,
        secondary_slot = -1,
    };
}
