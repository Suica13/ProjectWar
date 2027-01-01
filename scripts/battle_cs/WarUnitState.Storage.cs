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

public partial class WarUnitState
{
    private UnitColumns _data = new(1);
    private int _row;
    private ref UnitRow Data => ref _data.Other[_row];

    internal void Attach(UnitColumns columns, int index)
    {
        columns.Copy(index, _data, _row);
        _data = columns;
        _row = index;
    }

    internal bool Owns(UnitColumns data, int index) => ReferenceEquals(_data, data) && _row == index;
    internal void Detach() => Attach(new(1), 0);

    // Synchronous scene events (damage, a firing cue, boarding) can read the
    // current result before a turn ends. Publish only changed values, never
    // read this projection back into the simulation. Scene writes use typed
    // setters. The keys are allocated once across all actors.
    public Godot.Collections.Dictionary view { get; } = new();

    private void Set<[MustBeVariant] T>(ref T field, T value, in Variant key) where T : IEquatable<T>
    {
        if (field.Equals(value)) return;
        field = value;
        view[key] = Variant.From(value);
    }

    private static class Key
    {
        internal static readonly Variant team = nameof(WarUnitState.team);
        internal static readonly Variant hp = nameof(WarUnitState.hp);
        internal static readonly Variant entry_remaining = nameof(WarUnitState.entry_remaining);
        internal static readonly Variant exit_remaining = nameof(WarUnitState.exit_remaining);
        internal static readonly Variant emergency_return_remaining = nameof(WarUnitState.emergency_return_remaining);
        internal static readonly Variant facing = nameof(WarUnitState.facing);
        internal static readonly Variant boost_heat = nameof(WarUnitState.boost_heat);
        internal static readonly Variant dp = nameof(WarUnitState.dp);
        internal static readonly Variant burn_remaining = nameof(WarUnitState.burn_remaining);
        internal static readonly Variant stun_remaining = nameof(WarUnitState.stun_remaining);
        internal static readonly Variant shield_hp = nameof(WarUnitState.shield_hp);
        internal static readonly Variant awaiting_deployment = nameof(WarUnitState.awaiting_deployment);
        internal static readonly Variant exploded = nameof(WarUnitState.exploded);
        internal static readonly Variant boosting = nameof(WarUnitState.boosting);
        internal static readonly Variant boost_exhausted = nameof(WarUnitState.boost_exhausted);
        internal static readonly Variant guarding = nameof(WarUnitState.guarding);
        internal static readonly Variant variable_terrain = nameof(WarUnitState.variable_terrain);
        internal static readonly Variant is_player = nameof(WarUnitState.is_player);
        internal static readonly Variant parked_by = nameof(WarUnitState.parked_by);
        internal static readonly Variant actor_id = nameof(WarUnitState.actor_id);
        internal static readonly Variant owner_peer = nameof(WarUnitState.owner_peer);
        internal static readonly Variant fog_visibility = nameof(WarUnitState.fog_visibility);
        internal static readonly Variant presentation_active = nameof(WarUnitState.presentation_active);
        internal static readonly Variant order_move = nameof(WarUnitState.order_move);
        internal static readonly Variant order_aim = nameof(WarUnitState.order_aim);
        internal static readonly Variant order_target = nameof(WarUnitState.order_target);
        internal static readonly Variant order_zoom = nameof(WarUnitState.order_zoom);
        internal static readonly Variant drive_axes = nameof(WarUnitState.drive_axes);
        internal static readonly Variant order_boost = nameof(WarUnitState.order_boost);
        internal static readonly Variant order_guard = nameof(WarUnitState.order_guard);
        internal static readonly Variant order_tackle = nameof(WarUnitState.order_tackle);
        internal static readonly Variant order_scoped = nameof(WarUnitState.order_scoped);
        internal static readonly Variant order_fire = nameof(WarUnitState.order_fire);
        internal static readonly Variant order_secondary = nameof(WarUnitState.order_secondary);
        internal static readonly Variant order_system = nameof(WarUnitState.order_system);
        internal static readonly Variant order_boost_system = nameof(WarUnitState.order_boost_system);
        internal static readonly Variant order_flight = nameof(WarUnitState.order_flight);
        internal static readonly Variant order_transform = nameof(WarUnitState.order_transform);
        internal static readonly Variant skill_age = nameof(WarUnitState.skill_age);
        internal static readonly Variant skill_remaining = nameof(WarUnitState.skill_remaining);
        internal static readonly Variant skill_cooldown = nameof(WarUnitState.skill_cooldown);
        internal static readonly Variant skill_charge = nameof(WarUnitState.skill_charge);
        internal static readonly Variant form_cooldown = nameof(WarUnitState.form_cooldown);
        internal static readonly Variant evasion = nameof(WarUnitState.evasion);
        internal static readonly Variant evade_until = nameof(WarUnitState.evade_until);
        internal static readonly Variant skill_held = nameof(WarUnitState.skill_held);
        internal static readonly Variant flight_held = nameof(WarUnitState.flight_held);
        internal static readonly Variant transform_held = nameof(WarUnitState.transform_held);
        internal static readonly Variant boost_held = nameof(WarUnitState.boost_held);
        internal static readonly Variant flying = nameof(WarUnitState.flying);
        internal static readonly Variant transformed = nameof(WarUnitState.transformed);
        internal static readonly Variant in_space = nameof(WarUnitState.in_space);
        internal static readonly Variant submerged = nameof(WarUnitState.submerged);
        internal static readonly Variant elevation = nameof(WarUnitState.elevation);
        internal static readonly Variant tackle_direction = nameof(WarUnitState.tackle_direction);
        internal static readonly Variant knockback = nameof(WarUnitState.knockback);
        internal static readonly Variant slot = nameof(WarUnitState.slot);
        internal static readonly Variant secondary_slot = nameof(WarUnitState.secondary_slot);
    }

    public WarUnitState()
    {
        Data = UnitRow.Initial;
        view[Key.team] = _data.team[_row];
        view[Key.hp] = _data.hp[_row];
        view[Key.entry_remaining] = _data.entry_remaining[_row];
        view[Key.exit_remaining] = Data.exit_remaining;
        view[Key.emergency_return_remaining] = Data.emergency_return_remaining;
        view[Key.facing] = _data.facing[_row];
        view[Key.boost_heat] = _data.boost_heat[_row];
        view[Key.dp] = _data.dp[_row];
        view[Key.burn_remaining] = Data.burn_remaining;
        view[Key.stun_remaining] = _data.stun_remaining[_row];
        view[Key.shield_hp] = _data.shield_hp[_row];
        view[Key.awaiting_deployment] = _data.awaiting_deployment[_row];
        view[Key.exploded] = _data.exploded[_row];
        view[Key.boosting] = Data.boosting;
        view[Key.boost_exhausted] = Data.boost_exhausted;
        view[Key.guarding] = Data.guarding;
        view[Key.variable_terrain] = Data.variable_terrain;
        view[Key.is_player] = _data.is_player[_row];
        view[Key.parked_by] = Data.parked_by;
        view[Key.actor_id] = _data.actor_id[_row];
        view[Key.owner_peer] = _data.owner_peer[_row];
        view[Key.fog_visibility] = Data.fog_visibility;
        view[Key.presentation_active] = Data.presentation_active;
        view[Key.order_move] = _data.order_move[_row];
        view[Key.order_aim] = Data.order_aim;
        view[Key.order_target] = _data.order_target[_row];
        view[Key.order_zoom] = Data.order_zoom;
        view[Key.drive_axes] = Data.drive_axes;
        view[Key.order_boost] = _data.order_boost[_row];
        view[Key.order_guard] = _data.order_guard[_row];
        view[Key.order_tackle] = Data.order_tackle;
        view[Key.order_scoped] = Data.order_scoped;
        view[Key.order_fire] = _data.order_fire[_row];
        view[Key.order_secondary] = _data.order_secondary[_row];
        view[Key.order_system] = Data.order_system;
        view[Key.order_boost_system] = Data.order_boost_system;
        view[Key.order_flight] = Data.order_flight;
        view[Key.order_transform] = Data.order_transform;
        view[Key.skill_age] = Data.skill_age;
        view[Key.skill_remaining] = Data.skill_remaining;
        view[Key.skill_cooldown] = Data.skill_cooldown;
        view[Key.skill_charge] = Data.skill_charge;
        view[Key.form_cooldown] = Data.form_cooldown;
        view[Key.evasion] = Data.evasion;
        view[Key.evade_until] = Data.evade_until;
        view[Key.skill_held] = Data.skill_held;
        view[Key.flight_held] = Data.flight_held;
        view[Key.transform_held] = Data.transform_held;
        view[Key.boost_held] = Data.boost_held;
        view[Key.flying] = Data.flying;
        view[Key.transformed] = Data.transformed;
        view[Key.in_space] = Data.in_space;
        view[Key.submerged] = Data.submerged;
        view[Key.elevation] = Data.elevation;
        view[Key.tackle_direction] = Data.tackle_direction;
        view[Key.knockback] = Data.knockback;
        view[Key.slot] = Data.slot;
        view[Key.secondary_slot] = Data.secondary_slot;
    }
}
