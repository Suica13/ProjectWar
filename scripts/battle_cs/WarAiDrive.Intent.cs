using System;
using Godot;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarUnitState
{
    internal bool WantsSystem => hp < maximum_hp * 0.65 && skill_cooldown <= 0 && !active_system &&
        _primary.Count > 0 && visible_system(_primary) && hp > maximum_hp * Setting(_primary, "minHp");
    internal bool WantsExit => has_ejection && hp > 0 && hp < maximum_hp * 0.25 && mount_info.Count == 0;
}

public partial class WarWeaponController
{
    internal bool RangedSlot(int index) => _slots[index].Ranged;
    internal bool NeedsReload(int index, bool clear)
    {
        int cap = _slots[index].Capacity;
        return cap > 0 && rounds_left(index) < cap * (clear ? 0.4 : 0.01);
    }
}

public partial class WarAiDrive
{
    public int decision_due(WarUnitState unit, GDictionary state, double now)
    {
        if (now < Time(state, BattleKey.NextDecision)) return -1;
        int personality = state.TryGetValue(BattleKey.Personality, out var value) ? value.AsInt32() : unit.actor_id % 3;
        state[BattleKey.NextDecision] = now + (personality == 0 ? 0.18 : personality == 1 ? 0.22 : 0.32);
        return personality;
    }

    private GDictionary Command(WarUnitState unit, WarUnitState? target, GDictionary state, WarBattleGrid grid,
        WarThreatField? threats, in Engagement.Order plan, double distance, Vector2 destination, bool withdrawing, bool capturing,
        bool repairing, double now, int personality, double spacing, bool canTackle, bool relief)
    {
        int selected = plan.Slot;
        int artillery = plan.Artillery;
        bool scoped = plan.Scoped, clear = plan.Clear;
        var move = plan.Move;
        var aim = plan.Aim;
        var motor = unit.Motor;
        Drive flags = 0;
        if (withdrawing) flags |= Drive.Retreat;
        if (capturing) flags |= Drive.Capture;
        if (repairing) flags |= Drive.Repair;
        if (motor.Vehicle) flags |= Drive.Vehicle;
        if (scoped) flags |= Drive.Scoped;
        if (artillery >= 0) flags |= Drive.Artillery;
        if (target != null)
        {
            flags |= Drive.Target;
            if (distance > 100 && !unit.Weapons.RangedSlot(selected)) flags |= Drive.Chase;
        }

        var steering = steer(unit, state, grid, threats, move, now, personality,
            (int)flags, distance, motor.Capacity, motor.ThrustSpeed, spacing);
        int actions = (int)steering.Z;
        bool system = !repairing && target != null && unit.WantsSystem;
        bool exit = !repairing && unit.WantsExit;
        bool passive = repairing || system || exit;
        bool guard = !passive && (plan.Guard || (actions & 2) != 0);
        bool fire = !passive && !guard;
        bool tackle = canTackle && now >= Time(state, BattleKey.NextTackle) && unit.tackle_cooldown <= 0 &&
            !unit.boost_exhausted && target != null &&
            Vector2.FromAngle((float)unit.facing).Dot(unit.Body.Position.DirectionTo(target.Body.Position)) > 0.7 &&
            GD.Randf() < 0.002;
        if (tackle) state[BattleKey.NextTackle] = now + 45 + unit.actor_id % 16;

        var result = new GDictionary
        {
            [BattleKey.Tackle] = tackle, [BattleKey.Move] = new Vector2(steering.X, steering.Y), [BattleKey.Aim] = aim,
            [BattleKey.Target] = artillery >= 0 ? plan.Target :
                target != null ? unit.Body.Position + aim : destination,
            [BattleKey.Scoped] = scoped, [BattleKey.Fire] = fire && plan.Fire,
            [BattleKey.Secondary] = fire && plan.Secondary, [BattleKey.Slot] = selected, [BattleKey.Guard] = guard,
            [BattleKey.Boost] = (actions & 1) != 0, [BattleKey.System] = system && !exit, [BattleKey.Transform] = exit,
            [BattleKey.Flight] = (actions & 4) != 0, [BattleKey.Reload] = unit.Weapons.NeedsReload(selected, target == null)
        };
        if (artillery >= 0 && fire) result[BattleKey.ArtillerySlot] = artillery;
        if (relief && target != null && clear) result[BattleKey.AimActor] = target.actor_id;
        return result;
    }
}
