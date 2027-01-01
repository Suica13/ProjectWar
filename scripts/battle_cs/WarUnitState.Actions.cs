using System;
using Godot;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// One state object per combatant. Replication and scene callbacks write these
// exact properties. Numeric decisions never read back a scene node's fields.
public partial class WarUnitState
{
    public double dp_delay { get; set; }
    public double burn_tick { get; set; }
    public double protection { get; set; }
    public bool knocked_down { get; set; }

    public double skill_age { get => Data.skill_age; set => Set(ref Data.skill_age, value, Key.skill_age); }
    public double skill_remaining { get => Data.skill_remaining; set => Set(ref Data.skill_remaining, value, Key.skill_remaining); }
    public double skill_cooldown { get => Data.skill_cooldown; set => Set(ref Data.skill_cooldown, value, Key.skill_cooldown); }
    public double skill_charge { get => Data.skill_charge; set => Set(ref Data.skill_charge, value, Key.skill_charge); }
    public string charging_id { get; set; } = "";
    public double detonation_remaining { get; set; } = -1;
    public double form_cooldown { get => Data.form_cooldown; set => Set(ref Data.form_cooldown, value, Key.form_cooldown); }
    public double evasion { get => Data.evasion; set => Set(ref Data.evasion, value, Key.evasion); }
    public double evade_until { get => Data.evade_until; set => Set(ref Data.evade_until, value, Key.evade_until); }
    public Vector2 evade_direction { get; set; } = Vector2.Right;
    public double last_boost_tap { get; set; } = -10;
    public bool skill_held { get => Data.skill_held; set => Set(ref Data.skill_held, value, Key.skill_held); }
    public bool flight_held { get => Data.flight_held; set => Set(ref Data.flight_held, value, Key.flight_held); }
    public bool transform_held { get => Data.transform_held; set => Set(ref Data.transform_held, value, Key.transform_held); }
    public bool boost_held { get => Data.boost_held; set => Set(ref Data.boost_held, value, Key.boost_held); }
    public bool flying { get => Data.flying; set => Set(ref Data.flying, value, Key.flying); }
    public bool transformed { get => Data.transformed; set => Set(ref Data.transformed, value, Key.transformed); }

    public bool ignite(double duration)
    {
        if (duration <= 0 || hp <= 0 || invulnerable > 0 || duration < burn_remaining) return false;
        if (burn_remaining <= 0) burn_tick = 0;
        burn_remaining = duration;
        return true;
    }

    private static readonly StringName Absorb = "absorb";
    private enum Contact { Hull, Shield, Wrecked, Shattered }

    // Scene-side ray tests supply contact, not outcomes. No I-field reduction
    // is applied to a shield, true damage, melee, or an already-dead wreck.
    public double[] resolve_contact(GDictionary components, GDictionary bonuses,
        GDictionary hull, GDictionary shield, double skillBonus, double attackFactor,
        bool melee, bool shieldContact, bool rear, double trueDamage, double maxHp,
        GodotObject? field, GDictionary weapon, Vector2 towards)
    {
        bool bypass = !double.IsNaN(trueDamage);
        bool blocked = hp > 0 && shieldContact && shield_hp > 0 && !bypass;
        double critical = !blocked && rear ? 1.25 : 1.0;
        double bonus = skillBonus + Number(bonuses, melee ? "melee" : "shooting");
        var hit = resolve_hit(components, bonuses, blocked ? shield : hull, bonus, attackFactor,
            critical, guarding, evasion > 0, tackle_remaining > 0 && melee, trueDamage, blocked ? shield_hp : 0);
        double amount = hit[0], spill = 0, before = hp;
        Contact contact;
        if (hp <= 0)
        {
            hp -= amount;
            contact = hp <= -maxHp * 0.25 ? Contact.Shattered : Contact.Wrecked;
        }
        else if (blocked)
        {
            shield_hp = hit[2];
            spill = hit[3];
            hp -= spill;
            contact = Contact.Shield;
        }
        else
        {
            if (field != null && hit[1] > 0 && !bypass && !melee)
                amount -= field.Call(Absorb, amount * hit[1], weapon, towards).AsDouble();
            hp -= amount;
            contact = Contact.Hull;
        }
        return Reply([(int)contact, amount, before, critical, spill]);
    }

    // A shock impulse is published between hull damage and this transition.
    // An explicit stun follows the daze callback, which must see the daze time.
    public double[] hit_response(double damage, double critical, bool assaultArmor,
        bool comboControl, double percent, double flat, double factor,
        double maximum, double threshold, double stagger, double daze, double extra, double delay)
    {
        var hit = impact(dp, stun_remaining, knocked_down, protection, damage, critical, guarding,
            boosting && assaultArmor, comboControl, percent, flat, factor, tackle_remaining > 0,
            evasion > 0, maximum, threshold, stagger, daze, extra);
        dp = hit[0];
        stun_remaining = hit[1];
        knocked_down = hit[2] != 0;
        dp_delay = delay;
        if (hit[3] != 0) tackle_remaining = 0;
        return Reply([hit[3], hit[4]]);
    }

    // Corresponds to snapshot_schema.ABILITY_FIELDS in network column order.
    public Godot.Collections.Array skill_snapshot() => new()
    {
        skill_age, skill_remaining, skill_cooldown, skill_charge, charging_id,
        detonation_remaining, flying, transformed, evasion
    };

    public void reset_skills()
    {
        evade_until = detonation_remaining = -1;
        last_boost_tap = -10;
        skill_age = skill_remaining = skill_cooldown = skill_charge = form_cooldown = evasion = 0;
        skill_held = flight_held = transform_held = boost_held = flying = transformed = false;
        charging_id = "";
    }

    private double _evasionDuration;

    // The aircraft steers with facing. Aim only rotates the rider, never the
    // vehicle. Observers and the local motor use this same angle.
    public double body_facing()
    {
        if (mount_info.Count == 0 || order_aim.LengthSquared() < 0.001) return facing;
        const double yaw = Math.PI / 12;
        return facing + Math.Clamp(Mathf.AngleDifference(facing, order_aim.Angle()), -yaw, yaw);
    }

    public double evasion_rotation(double extrapolation)
    {
        if (evasion <= 0 || hp <= 0 || _evasionDuration <= 0) return 0;
        double remaining = Math.Clamp((evasion - extrapolation) / _evasionDuration, 0, 1);
        return Math.Tau * (1 - remaining * remaining);
    }

    public void hold_stick_boost()
    {
        boost_held = true;
        last_boost_tap = -10;
    }

    public double boost_cost(double amount, double multiplier)
        => (burn_remaining > 0 ? amount * 1.25 : amount) * multiplier;

    public bool evade(double capacity, double cost, double duration, bool equipped, bool locked,
        Vector2 move, Vector2 forward)
    {
        double heat = evasion_heat(hp, entry_remaining, sim_time, evade_until,
            evasion, boost_exhausted, equipped, locked, boost_heat, capacity, cost);
        if (heat < 0) return false;
        evade_until = sim_time + duration;
        last_boost_tap = -10;
        evasion = duration;
        evade_direction = move.LengthSquared() > 0.01 ? move.Normalized() : forward;
        boost_heat = heat;
        boost_exhausted = heat >= capacity;
        boosting = knocked_down = false;
        dp = stun_remaining = dp_delay = 0;
        return true;
    }

    private const int Tap = 1, SystemPhase = 2, FormPhase = 4;
    public bool has_actions { get; set; }
    public bool has_ejection { get; set; }
    public bool active_system { get; private set; }
    // These are live aliases. In-place changes and replacement dictionaries
    // from reconciliation are both visible without re-reading actor nodes.
    // Live alias for network snapshots and weapons. A replacement dictionary
    // is published by the actor setter, edits within it need no copy.
    public GDictionary turret_angles { get; set; } = new();
    public GDictionary part_damage { get; set; } = new();
    public GDictionary mount_info { get; set; } = new();
    private GDictionary _passives = null!;
    private static readonly Variant EvadeTag = "emergency_evasion", HeadTag = "head";
    private static readonly StringName DispatchAbility = "_dispatch_ability";
    private bool _canFly, _flightWeapons, _canTransform, _overboost, _overdrive, _exam;
    private double _flightHeat = 12, _flightDelay = 0.5, _systemDrain, _systemStop = 0.1;
    internal double FlightHeight { get; private set; } = 30;
    internal bool DeployedForm { get; private set; }
    internal bool UnlimitedBoost { get; private set; }
    internal bool FullBoost { get; private set; }
    internal double BoostConsumption { get; private set; } = 1;
    internal double BoostRecovery { get; private set; } = 1;
    internal double SystemSpeed { get; private set; } = 1;

    public void bind_skills(GDictionary passives, bool ejection, bool available)
    {
        _passives = passives;
        has_actions = available;
        has_ejection = ejection;
    }

    public void bind_flight(bool equipped, bool armament, double rate, double cooldown, double height)
    {
        _canFly = equipped;
        _flightWeapons = armament;
        _flightHeat = rate;
        _flightDelay = cooldown;
        FlightHeight = height;
    }

    public void bind_transform(bool equipped, bool deployed)
    {
        _canTransform = equipped;
        DeployedForm = deployed;
    }

    // Starting, ending, death and network restoration all update the same
    // active property in the scene. Decode the authored multipliers once.
    public void bind_system(bool active, bool exam, string type, bool armed, double drain,
        double stop, double consumption, double recovery, double speed)
    {
        active_system = active;
        _exam = exam;
        _overboost = type == "overboost";
        _overdrive = type == "overdrive";
        _systemDrain = drain;
        _systemStop = stop;
        FullBoost = type == "fullboost";
        UnlimitedBoost = _overboost && !armed;
        BoostConsumption = consumption;
        BoostRecovery = recovery;
        SystemSpeed = speed;
    }

    // Match the scene's AbilityEvent values. Only a transition that needs a
    // scene side effect crosses the boundary. A transition may replace the
    // loadout synchronously, so read the next edge from the live state.
    private enum AbilityEvent { Evade, Hold, Flight, SpaceLoadout, Transform, Dead, Detonate, Drained, Expired }
    private void NotifyAbility(double delta, AbilityEvent kind) =>
        _actionNode.Call(DispatchAbility, delta, (int)kind);
    private bool ActionLocked => Weapons.blocked(Weapons.special_stage.Count != 0 || clash.Count != 0, Weapons.HasJobs);

    public void step_abilities(double delta)
    {
        int phases = AbilityInput(delta);
        if (phases == 0) return;
        if ((phases & Tap) != 0)
        {
            bool human = is_player || owner_peer > 0;
            if (boost_pressed(human, human && _passives.ContainsKey(EvadeTag), ActionLocked))
                NotifyAbility(delta, AbilityEvent.Evade);
        }
        if ((phases & SystemPhase) != 0) StepSystem(delta, true);
        if ((phases & FormPhase) == 0) return;
        // Continuous flight consumes heat. A live charge still needs the
        // stun/channel interrupt gate, even without a fresh button edge.
        if (!flying && skill_charge == 0 &&
            order_flight == flight_held && order_transform == transform_held) return;
        var flight = (Flight)change_flight(order_flight, order_transform,
            form_blocked(mount_info.Count != 0, part_damage.Count != 0),
            ActionLocked, in_space, _canFly, _flightWeapons, order_flight && in_space && Weapons.attacking, _flightDelay);
        if (flight == Flight.Blocked) return;
        double heat = _flightHeat;
        if (flight == Flight.SpaceLoadout) NotifyAbility(delta, AbilityEvent.SpaceLoadout);
        else if (flight == Flight.Toggle) NotifyAbility(delta, AbilityEvent.Flight);
        if (change_transform(delta, order_flight, order_transform, heat, FullBoost ? BoostConsumption : 1,
            _canTransform, order_transform && Weapons.attacking))
            NotifyAbility(delta, AbilityEvent.Transform);
    }

    public void step_system(double delta, bool inputAllowed) => StepSystem(delta, inputAllowed);

    internal void StepSystem(double delta, bool inputAllowed)
    {
        if (active_system || hp <= 0 || detonation_remaining >= 0)
        {
            bool authority = (_systemDrain > 0 || detonation_remaining >= 0) &&
                Body.GetParent().Get(Authority).AsBool();
            var result = (SystemEvent)advance_system(delta, active_system, maximum_hp,
                _systemDrain, _systemStop, _overboost, _overdrive,
                _exam && part_damage.ContainsKey(HeadTag), authority);
            switch (result)
            {
                case SystemEvent.Dead: NotifyAbility(delta, AbilityEvent.Dead); return;
                case SystemEvent.Detonate: NotifyAbility(delta, AbilityEvent.Detonate); return;
                case SystemEvent.Drained: NotifyAbility(delta, AbilityEvent.Drained); return;
                case SystemEvent.Expired: NotifyAbility(delta, AbilityEvent.Expired); break;
            }
        }
        bool eject = order_transform && has_ejection;
        bool hold = eject || order_system || order_boost_system;
        if (!inputAllowed || !hold || (skill_held && !eject))
        {
            if (!hold && skill_held) skill_held = false;
            if (skill_charge != 0) skill_charge = 0;
            if (charging_id.Length != 0) charging_id = "";
            return;
        }
        NotifyAbility(delta, AbilityEvent.Hold);
    }

    private int AbilityInput(double delta)
    {
        bool equipped = has_actions, active = active_system, boost = order_boost;
        bool system = order_system || order_boost_system;
        bool flight = order_flight, transform = order_transform, hasEjection = has_ejection;
        if (skill_cooldown != 0) skill_cooldown = Decay(skill_cooldown, delta);
        if (form_cooldown != 0) form_cooldown = Decay(form_cooldown, delta);
        if (evasion != 0) evasion = Decay(evasion, delta);
        if (!equipped && !active && detonation_remaining < 0 && !flying && !transformed) return 0;
        int phases = boost && !boost_held && sim_time >= evade_until ? Tap : 0;
        if (boost_held != boost) boost_held = boost;
        if (hp <= 0 || active || detonation_remaining >= 0 || skill_held || skill_charge != 0 ||
            charging_id.Length != 0 || system || (transform && hasEjection))
            return phases | SystemPhase | FormPhase;
        // Held form buttons without an edge cannot toggle a form. Only
        // active flight has a continuous cost. System/charge handling above
        // must still see a new stun or lock before this idle shortcut.
        if (flying || flight != flight_held || transform != transform_held) phases |= FormPhase;
        return phases;
    }

    public bool boost_pressed(bool human, bool emergency, bool locked)
    {
        if (locked) return false;
        if (human && hp > 0 && evasion <= 0 && sim_time - last_boost_tap <= 0.3 &&
            emergency && !boost_exhausted) return true;
        last_boost_tap = sim_time;
        return false;
    }

    public bool form_blocked(bool mounted, bool damaged)
        => mounted || damaged || emergency_return_remaining >= 0;

    // Flight feedback may swap the whole loadout. Evaluate the transform
    // edge only after its caller has installed the new rig and weapon list.
    private enum Flight { Blocked, Unchanged, Toggle, SpaceLoadout }
    public int change_flight(bool flight, bool transform, bool blocked, bool locked,
        bool space, bool equipped, bool armament, bool attacking, double cooldown)
    {
        if (hp <= 0) return (int)Flight.Blocked;
        if (stun_remaining > 0 || locked)
        {
            skill_charge = 0;
            if (stun_remaining > 0) flying = false;
            return (int)Flight.Blocked;
        }
        if (blocked)
        {
            flight_held = flight;
            transform_held = transform;
            return (int)Flight.Blocked;
        }
        if (space) flying = false;
        if (flight && !flight_held && equipped && form_cooldown == 0)
        {
            if (space && armament && !attacking)
            {
                transformed = !transformed;
                return (int)Flight.SpaceLoadout;
            }
            if (!space && !boost_exhausted)
            {
                flying = !flying;
                form_cooldown = cooldown;
                return (int)Flight.Toggle;
            }
        }
        return (int)Flight.Unchanged;
    }

    public bool change_transform(double delta, bool flight, bool transform,
        double heatRate, double multiplier, bool equipped, bool attacking)
    {
        flight_held = flight;
        if (flying)
        {
            boost_heat += boost_cost(heatRate, multiplier) * delta;
            if (boost_exhausted) flying = false;
        }
        if (transform && !transform_held && equipped && form_cooldown == 0 && !attacking)
        {
            transformed = !transformed;
            return true;
        }
        transform_held = transform;
        return false;
    }

    public bool system_gate(string id, string type, bool headLost, bool permanent,
        string form, bool mounted, bool locked, bool melee, bool burst,
        bool active, bool fullBoost, double minimum)
    {
        if (id == "EXAM" && headLost || permanent && id == form) return false;
        if ((type is "armor_purge" or "ejection") &&
            (mounted || emergency_return_remaining >= 0 || tackle_remaining > 0 || evasion > 0)) return false;
        return system_available(type == "ejection", active, fullBoost, skill_cooldown,
            hp, minimum, stun_remaining, entry_remaining, locked, melee, burst);
    }

    private enum SystemEvent { None, Dead, Detonate, Drained, Expired }
    public int advance_system(double delta, bool active, double maxHp, double drain,
        double stop, bool overboost, bool overdrive, bool lostCamera, bool authority)
    {
        if (hp <= 0) return (int)SystemEvent.Dead;
        if (detonation_remaining >= 0)
        {
            detonation_remaining = Decay(detonation_remaining, delta);
            if (detonation_remaining == 0 && authority)
            {
                detonation_remaining = -1;
                invulnerable = 0;
                return (int)SystemEvent.Detonate;
            }
        }
        if (!active) return (int)SystemEvent.None;
        var r = tick_system(delta, skill_age, skill_remaining, hp, maxHp, drain, stop,
            overboost, overdrive, lostCamera, authority);
        skill_age = r[0];
        skill_remaining = r[1];
        hp = r[2];
        return (int)(hp <= 0 ? SystemEvent.Drained : r[3] != 0 ? SystemEvent.Expired : SystemEvent.None);
    }

    public bool charge_system(double delta, bool held, bool ejecting, bool allowed,
        string id, double seconds)
    {
        if (!held) skill_held = false;
        if (!held || !allowed || (skill_held && !ejecting))
        {
            skill_charge = 0;
            charging_id = "";
            return false;
        }
        var charge = system_input(delta, skill_charge, seconds, charging_id != id);
        charging_id = id;
        skill_charge = charge[0];
        return charge[1] != 0;
    }

    public bool purge_allowed(bool ejecting, bool available, bool armorPurge, bool hasForm, string form)
        => hp > 0 && (ejecting ? available && (form is "" or "armor_purge") : armorPurge && !hasForm);

    public void activate_system(double seconds, double cooldown, bool purge, bool overboost,
        bool armed, double heal, double maxHp, bool authority)
    {
        skill_age = skill_charge = 0;
        skill_remaining = seconds;
        skill_cooldown = purge ? 0 : seconds + cooldown;
        skill_held = true;
        charging_id = "";
        // Purge recovery uses the new form's maximum HP after rig replacement.
        if (purge) return;
        if (authority) hp = system_heal(hp, maxHp, heal, false);
        if (overboost)
        {
            boost_heat = 0;
            boost_exhausted = false;
        }
        if (armed) detonation_remaining = seconds;
        guarding = false;
    }

    public void end_system(bool dead)
    {
        skill_remaining = 0;
        if (dead || charging_id != "ejection")
        {
            skill_charge = 0;
            charging_id = "";
        }
        if (dead)
        {
            detonation_remaining = -1;
            flying = false;
        }
    }

    public bool shutdown_overdrive()
    {
        boosting = guarding = false;
        if (knocked_down) return false;
        stun_remaining = Math.Max(stun_remaining, 1);
        return true;
    }
}
