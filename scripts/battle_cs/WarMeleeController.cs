using System;
using Godot;
using GDictionary = Godot.Collections.Dictionary;
using GArray = Godot.Collections.Array;

namespace ProjectWar.Battle;

// No engine state in these decisions. An input counts on its rising edge and
// network presses are cumulative, so a resent packet cannot win a clash twice.
internal static class MeleeRules
{
    internal const double Duration = 3, TackleDuration = 1, TackleCooldown = 3;
    internal static bool Eligible(double hp, double stun, double immunity, bool engaged, double ready, double now,
        bool active, bool vehicle, bool finisher, bool special, double age, double start, double end, double speed) =>
        hp > 0 && stun <= 0 && immunity <= 0 && !engaged && ready <= now && active && !vehicle && finisher &&
        !special && age >= Math.Max(0, start - .22 / speed) && age < end + .12 / speed;

    internal static int NextPress(bool ai, long id, bool fire, bool held, double elapsed, int accepted, ref double next)
    {
        if (ai)
        {
            if (elapsed < next) return 0;
            next = elapsed + .65 + id % 3 * .12;
        }
        else if (!fire || held) return 0;
        return accepted < (int)(elapsed * 12) + 1 ? accepted + 1 : 0;
    }

    internal static double Gain(double unit, double skill) => .159375 * Math.Max(.1, 1 + (unit + skill) / 100);
    internal static int Accept(int count, int accepted, double age) =>
        Math.Max(accepted, Math.Clamp(count, 0, (int)(Math.Clamp(age, 0, Duration) * 12) + 1));
    internal static double Pressure(double current, int count, double gain, int side) =>
        Math.Clamp(current + count * gain * side, -1, 1);
    internal static int Outcome(double progress, double time) =>
        Math.Abs(progress) >= 1 ? (progress > 0 ? 1 : -1) : time >= Duration ? 2 : 0;
    internal static bool CanTackle(bool hasSkill, bool forced, bool mounted, double hp, double entry, double stun,
        double active, double cooldown, bool clash, bool locked, bool exhausted) =>
        (hasSkill || forced && !mounted) && hp > 0 && entry <= 0 && stun <= 0 && active <= 0 &&
        cooldown <= 0 && !clash && !locked && !exhausted;
}

// Main-thread boundary. Clash dictionaries are the exact same records held by
// networking and HUD. The state columns and rig clock do not need node readback.
public partial class WarMeleeController : RefCounted
{
    private static readonly StringName Clash = "clash", Ready = "clash_ready", Lead = "replica_lead",
        Attack = "attack_clip", PlayAttack = "play_attack";

    private static double Value(GDictionary map, string key, double fallback) =>
        map.TryGetValue(key, out var result) ? result.AsDouble() : fallback;

    public int tackle_grade(GDictionary source) => TackleLevel(source);

    internal static int TackleLevel(GDictionary source)
    {
        if (!source.TryGetValue("abilities", out var abilities)) return 0;
        using var list = abilities.AsGodotArray();
        foreach (var entry in list)
        {
            using var ability = entry.AsGodotDictionary();
            if (ability["id"].AsString() == "tackle")
                return WarUnitState.SkillLevel(ability);
        }
        return 0;
    }

    public bool eligible(WarUnitState a, double ready, double time, bool vehicle, bool finisher, GDictionary stage)
    {
        var gun = a.Weapons;
        if (gun.ProtectedSwing) return false;
        return MeleeRules.Eligible(a.hp, a.stun_remaining, a.invulnerable, a.clash.Count > 0, ready, time,
            gun.combo >= 0, vehicle, finisher, gun.special_stage.Count > 0, gun.combo_age,
            Value(stage, "hitStart", .2), Value(stage, "hitEnd", .4), Value(stage, "meleeSpeed", 1));
    }

    public bool opposed(WarUnitState a, WarUnitState b) =>
        Math.Abs(Math.IEEERemainder(a.facing - b.facing + Math.PI, Math.Tau)) < Math.PI / 6;

    public void begin(WarUnitState a, GDictionary record, Vector2 opponent, int side, int slot)
    {
        var position = a.Body.Position;
        double angle = position.AngleToPoint(opponent);
        if (side < 0) angle -= 40 * Math.PI / 180;
        using var clash = new GDictionary
        {
            ["record"] = record, ["side"] = side, ["slot"] = slot, ["accepted"] = 0,
            ["held"] = a.order_fire, ["next_ai_press"] = .45 + a.actor_id % 4 * .08,
            ["position"] = position, ["facing"] = angle
        };
        a.Body.Set(Clash, clash);
        a.stun_remaining = 0;
        a.Display.Set(Attack, "");
        a.Rig.state_clip = "";
        a.Rig.pose_valid = false;
        a.Weapons.ResetForClash();
        hold(a);
        a.Body.ResetPhysicsInterpolation();
    }

    public void cancel_reloads(WarUnitState a) => a.Weapons.CancelClashReloads();

    public void hold(WarUnitState a)
    {
        var body = a.Body;
        var anchor = a.clash["position"].AsVector2();
        bool moved = !body.Position.IsEqualApprox(anchor) || !a.Display.Get(Lead).AsVector2().IsZeroApprox();
        body.Position = anchor;
        a.facing = a.clash["facing"].AsDouble();
        body.Velocity = a.knockback = a.order_move = Vector2.Zero;
        a.order_boost = a.order_guard = a.boosting = a.guarding = false;
        a.Motor.boost_impulse_pending = a.Motor.boost_held = false;
        a.Motor.boost_age = a.Motor.boost_initial_speed = 0;
        a.Rig.moving = a.Rig.boosting = a.Rig.guarding = false;
        a.Display.Rotation = (float)a.facing;
        a.Rig.weapon_slot = a.clash["slot"].AsInt32();
        if (!moved) return;
        a.Display.Set(Lead, Vector2.Zero);
        a.Display.Position = new Vector2(0, (float)-a.elevation);
        body.ResetPhysicsInterpolation();
    }

    public void release(WarUnitState a, double now)
    {
        a.clash.Clear();
        a.Body.Set(Ready, now + 1.5);
        a.order_fire = false;
        a.Weapons.primary_held = true;
        a.Display.Set(Attack, "");
        a.Rig.weapon_slot = a.slot;
        a.Rig.pose_valid = false;
    }

    public bool interrupted(WarUnitState a, WarUnitState b, bool contact) =>
        a.hp <= 0 || b.hp <= 0 || a.stun_remaining > 0 || b.stun_remaining > 0 || !contact ||
        a.Weapons.damage_blocked(a.clash["slot"].AsInt32()) || b.Weapons.damage_blocked(b.clash["slot"].AsInt32());

    public double advance(GDictionary record, double dt)
    {
        double time = record["elapsed"].AsDouble() + dt;
        record["elapsed"] = time;
        record["spark"] = record["spark"].AsDouble() + dt;
        return time;
    }

    public int press(WarUnitState a, double time)
    {
        var input = a.clash;
        bool ai = !a.is_player && a.owner_peer == 0;
        double next = ai ? input["next_ai_press"].AsDouble() : 0;
        int count = MeleeRules.NextPress(ai, a.actor_id, a.order_fire, input["held"].AsBool(),
            time, input["accepted"].AsInt32(), ref next);
        input["held"] = a.order_fire;
        if (ai && input["next_ai_press"].AsDouble() != next) input["next_ai_press"] = next;
        return count;
    }

    public double gain(double unit, double skill) => MeleeRules.Gain(unit, skill);

    public void accept_press(WarUnitState actor, int count, double age, double multiplier)
    {
        var input = actor.clash;
        if (input.Count == 0) return;
        int previous = input["accepted"].AsInt32();
        int accepted = MeleeRules.Accept(count, previous, age);
        input["accepted"] = accepted;
        using var record = input["record"].AsGodotDictionary();
        record["progress"] = MeleeRules.Pressure(record["progress"].AsDouble(), accepted - previous,
            multiplier, input["side"].AsInt32());
    }

    public int outcome(GDictionary record) => MeleeRules.Outcome(record["progress"].AsDouble(), record["elapsed"].AsDouble());

    public void draw_side(WarUnitState a, WarUnitState other, int sign)
    {
        a.stun_remaining = .6;
        var kick = other.Body.Position.DirectionTo(a.Body.Position) * 315;
        a.knockback = kick.IsZeroApprox() ? new Vector2(315 * sign, 0) : kick;
        a.Rig.state_clip = "Common_Daze";
    }

    public bool can_counter(WarUnitState a, GDictionary counter) =>
        !a.Weapons.damage_blocked(a.slot) && a.Weapons.counter_stance &&
        counter.TryGetValue("enabled", out var enabled) && enabled.AsBool() &&
        counter.TryGetValue("active", out var active) && active.AsBool() && a.stun_remaining <= 0;

    public void apply_counter(WarUnitState defender, WarUnitState attacker, GDictionary counter,
        GArray slots, bool push)
    {
        defender.Weapons.counter_stance = false;
        attacker.Weapons.combo = -1;
        attacker.Weapons.clear_pending();
        attacker.stun_remaining = Value(counter, "stunSeconds", 1.5);
        attacker.Rig.state_clip = "Common_Stagger";
        attacker.knocked_down = true;
        defender.facing = defender.Body.Position.AngleToPoint(attacker.Body.Position);
        using var stage = counter["stage"].AsGodotDictionary();
        defender.Weapons.begin_special(defender.slot, stage, slots, push, 1, 1);
    }

    public bool try_tackle(WarUnitState a, int grade, bool force, double capacity, double heat, GDictionary hits)
    {
        var gun = a.Weapons;
        if (!MeleeRules.CanTackle(grade > 0, force, a.mount_info.Count > 0, a.hp, a.entry_remaining, a.stun_remaining,
            a.tackle_remaining, a.tackle_cooldown, a.clash.Count > 0,
            gun.blocked(gun.special_stage.Count > 0 || a.clash.Count > 0, gun.HasJobs), a.boost_exhausted)) return false;
        a.tackle_remaining = MeleeRules.TackleDuration;
        a.tackle_cooldown = MeleeRules.TackleCooldown;
        a.tackle_direction = a.facing;
        hits.Clear();
        a.order_fire = a.order_secondary = a.order_guard = a.order_boost = false;
        gun.clear_pending();
        gun.combo = -1;
        a.boost_heat = Math.Min(capacity, a.boost_heat + WarUnitState.ManeuverCost(grade, heat));
        a.boost_exhausted = a.boost_heat >= capacity;
        a.Display.Call(PlayAttack, "Common_Push_A");
        return true;
    }

    public int counter_slot(WarUnitState winner, GArray slots) => winner.Weapons.CounterSlot(slots);

    public void finish(WarUnitState winner, WarUnitState loser, int slot, GDictionary weapon, GArray slots,
        bool push, bool tackle)
    {
        winner.facing = winner.Body.Position.AngleToPoint(loser.Body.Position);
        if (tackle)
        {
            winner.tackle_remaining = 0;
            loser.facing = loser.Body.Position.AngleToPoint(winner.Body.Position);
            winner.Display.Rotation = (float)winner.facing;
            loser.Display.Rotation = (float)loser.facing;
            loser.Weapons.combo = -1;
            loser.Weapons.clear_pending();
        }
        bool hasFinisher = weapon.TryGetValue("clashFinish", out var finisher);
        using var stage = hasFinisher ? finisher.AsGodotDictionary() : FallbackTackle();
        winner.Weapons.begin_special(slot, stage, slots, push, 1.5, 2);
        if (!tackle) winner.Weapons.melee_payload["clash_finisher"] = true;
        winner.Weapons.melee_payload["clash_knockback"] = 420.0;
        // The fallback tackle uses the longer default stun despite a 1s clip.
        loser.stun_remaining = (hasFinisher ? Value(stage, "animationDuration", 1.6) : 1.6) + .3;
        loser.Rig.state_clip = "Common_Daze";
    }

    private static GDictionary FallbackTackle()
    {
        using var damage = new GDictionary { ["melee"] = 2000 };
        return new GDictionary
        {
            ["clip"] = "Common_Push_A", ["animationDuration"] = 1.0, ["hitStart"] = .1,
            ["hitEnd"] = .4, ["damageComponents"] = damage, ["dpDamage"] = 500
        };
    }

    public GDictionary tackle_weapon(int grade)
    {
        using var damage = new GDictionary { ["meleeShell"] = grade >= 2 ? 2500.0 : 2000.0 };
        using var direct = new GDictionary { ["dp"] = grade >= 2 ? 3500.0 : 2500.0 };
        using var profile = new GDictionary { ["direct"] = direct };
        return new GDictionary
        {
            ["id"] = grade >= 2 ? "Common_Push_A_Lv2" : "Common_Push_A", ["name"] = "\u51b2\u649e",
            ["type"] = "melee", ["damageComponents"] = damage, ["damageProfile"] = profile
        };
    }

    public bool hit_candidate(WarUnitState a, WarUnitState b, GDictionary hits, double reach) =>
        a != b && a.team != b.team && !b.exploded && !b.awaiting_deployment && !hits.ContainsKey(b.actor_id) &&
        a.Body.Position.DistanceTo(b.Body.Position) <= reach;

    public bool protected_swing(WarUnitState actor) => actor.Weapons.ProtectedSwing;

    public bool counter_eligible(WarUnitState victim, bool force) =>
        victim.hp > 0 && !victim.Weapons.ProtectedSwing &&
        (force || victim.Weapons.combo >= 0 && victim.Weapons.special_stage.Count == 0);

    public bool nearer_wall(Vector2 origin, Vector2 direction, Vector2 point, Vector2 closest) =>
        point.IsFinite() && direction.Dot(point - origin) >= 0 &&
        (!closest.IsFinite() || origin.DistanceSquaredTo(point) < origin.DistanceSquaredTo(closest));

    public Vector2 hit(WarUnitState a, WarUnitState b, int grade)
    {
        var point = (a.Body.Position + b.Body.Position) * .5f;
        point.Y -= (float)((a.elevation + b.elevation) * .5);
        using var weapon = tackle_weapon(grade);
        bool braced = b.Weapons.ProtectedSwing;
        if (braced) weapon["tackleAbsorbed"] = true;
        b.Body.Call("apply_weapon_hit", weapon, a.Body.Position, a.Body);
        if (b.hp > 0 && !braced) b.knockback = Vector2.FromAngle((float)a.tackle_direction) * 315;
        return point;
    }
}
