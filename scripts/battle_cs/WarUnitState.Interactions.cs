using Godot;
using GDictionary = Godot.Collections.Dictionary;
using GArray = Godot.Collections.Array;
using static ProjectWar.Battle.UnitInteractionRules;

namespace ProjectWar.Battle;

public partial class WarUnitState
{
    private Operator OperatorState() => new(is_player || owner_peer > 0, parked_by >= 0,
        awaiting_deployment, mount_info.Count != 0, hp <= 0, entry_remaining > 0, exit_remaining > 0,
        emergency_return_remaining >= 0, stun_remaining > 0, clash.Count != 0, tackle_remaining > 0,
        evasion > 0, Weapons.attacking, ActionLocked, transformed, active_system);

    public bool pilot_transfer(bool ended, bool board, bool onFoot, double now, double next)
        => OperatorState().Transfer(ended, board, onFoot, now, next);

    public bool pilot_exit() => !_motor.Flies && !boosting;

    public bool board_candidate(int requested, double distance, double best, bool picked) =>
        BoardingCandidate(requested, actor_id, hp > 0 && !exploded, awaiting_deployment,
            stun_remaining > 0, distance, best, picked);

    public bool reserve_capture(int hull, bool own, int owner, GDictionary captured)
    {
        if (own) return false;
        captured[actor_id] = hull;
        return team != owner;
    }

    public void reserve_sortie(int hull, int cost, GDictionary costs, GDictionary outstanding)
    {
        costs[actor_id] = cost;
        outstanding[hull] = team;
    }

    public GDictionary pilot_loss(bool foot, int reserved, int cost, int sortieCost,
        GDictionary captured, GDictionary outstanding, GDictionary abandoned)
    {
        int id = actor_id;
        int carried = captured.TryGetValue(id, out var index) ? index.AsInt32() : -1;
        var result = ResolveLoss(id, parked_by >= 0, foot, reserved, carried, cost, sortieCost, team,
            key => outstanding.TryGetValue(key, out var owner) ? owner.AsInt32() : -1);
        if (result.Hull >= 0)
        {
            outstanding.Remove(result.Hull);
            switch (result.Kind)
            {
                case LossKind.Parked: abandoned.Remove(id); break;
                case LossKind.Captured:
                    captured.Remove(id);
                    abandoned.Remove(result.Hull);
                    break;
                case LossKind.Pilot: abandoned[result.Hull] = team; break;
            }
        }
        return new GDictionary
        {
            ["hull"] = result.Hull, ["pilot"] = result.Kind == LossKind.Pilot,
            ["retire"] = result.Kind == LossKind.Captured, ["cost"] = result.Cost,
            ["debit"] = result.Debit, ["team"] = result.Team
        };
    }

    public bool can_ride(bool returnAllowed, bool entering, bool airborne, bool vehicle, bool supported)
        => CanRide(in_space, mount_info.Count != 0, carrying, returnAllowed, exit_remaining > 0,
            entering, transformed, evasion > 0, cliff_fall, airborne, vehicle || _motor.IsTank, supported);

    public bool can_dismount(bool authority) => OperatorState().Dismount(authority);

    public bool serviceable(GDictionary site, string kind, Vector2 at, double range) =>
        Serviceable(Label(site, "kind") == kind, Enabled(site, "online"), Setting(site, "hp"),
            site["owner"].AsInt32(), team, Body.Position.DistanceSquaredTo(at), range);

    public bool call_sfs(GDictionary calls, GDictionary cooldowns, string site, double now, double duration)
    {
        if (calls.ContainsKey(site) || Setting(cooldowns, site) > now) return false;
        foreach (var request in calls)
        {
            using var waiting = request.Value.AsGodotArray();
            if (waiting[0].AsInt32() == actor_id) return false;
        }
        calls[site] = new GArray { actor_id, now + duration };
        return true;
    }

    public bool launch_sfs(GDictionary calls, GDictionary cooldowns, string site, bool valid, double now,
        double deadline, double cooldown)
    {
        var action = CheckLaunch(valid, now, deadline);
        if (action == Launch.Wait) return false;
        calls.Remove(site);
        if (action != Launch.Board) return false;
        cooldowns[site] = now + cooldown;
        return true;
    }

    public bool damage_sfs(GDictionary calls, GDictionary riders, double damage)
    {
        foreach (var request in calls)
        {
            using var waiting = request.Value.AsGodotArray();
            if (waiting[0].AsInt32() != actor_id) continue;
            calls.Remove(request.Key);
            break;
        }
        if (damage <= 0 || !riders.TryGetValue(actor_id, out var remaining)) return false;
        double left = remaining.AsDouble() - damage;
        riders[actor_id] = left;
        return left <= 0;
    }

    public void mount_sfs()
    {
        evasion = 0;
        tackle_remaining = 0;
        Body.Velocity = Body.Velocity.Project(Vector2.FromAngle((float)facing));
        cliff_fall = false;
        vertical_speed = 0;
    }

    public bool tool_equipped(GArray ids, string tool, bool requireReady)
    {
        if ((uint)slot >= (uint)ids.Count || hp <= 0 || awaiting_deployment || entry_remaining > 0 ||
            carrying || ids[slot].AsString() != tool) return false;
        return !requireReady || (!Weapons.damage_blocked(slot) && !ActionLocked && Weapons.combo < 0 &&
            stun_remaining <= 0 && tackle_remaining <= 0 && emergency_return_remaining < 0 &&
            parked_by < 0 && exit_remaining <= 0);
    }

    public bool can_place(bool beacon, bool airborne, Vector2 point, Rect2 bounds, Vector2 size,
        double reach, int amount, int cost) =>
        CanPlace(beacon, in_space, airborne, Body.Position, point, bounds, size, reach, amount, cost);

    public bool tool_swing_allowed() => !guarding && !order_guard && evasion <= 0 && !order_tackle;
    public bool tool_reaches(bool building, int ammo, int cost, double health, double capacity,
        double ready, Vector2 point, double reach) =>
        CanWork(building, ammo, cost, health, capacity, ready, Body.Position, point, reach, Weapons.switch_remaining, facing);

    public bool stroke_step(GDictionary job, double dt, double duration, double contact)
    {
        invulnerable = 0;
        var stroke = AdvanceStroke(Setting(job, "time"), dt, duration, contact);
        job["time"] = stroke.Clock;
        return stroke.Contact;
    }

    public bool assemble(GDictionary site, int required, double capacity)
    {
        var result = Assemble(site["strokes"].AsInt32(), required, Setting(site, "hp"), capacity);
        site["strokes"] = result.Strokes;
        site["hp"] = result.Hp;
        return result.Finished;
    }
}
