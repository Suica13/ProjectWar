using Godot;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// The scene owns catalog resources and cues. Decode settings on loadout changes
// and keep command/disruption decisions on the same state as the motor.
public partial class WarUnitState
{
    private static readonly StringName LaunchAbility = "_launch_ability", ActorConfig = "config";
    private GDictionary _primary = null!, _boostSpec = null!, _ejectSpec = null!;
    private double _rollCost;
    private int _rollLevel, _tackleLevel, _armorLevel, _comboLevel;
    internal double BoostSpeedBonus { get; private set; }

    internal static int SkillLevel(GDictionary spec)
        => System.Math.Clamp((int)Setting(spec, "level", 1), 1, 3);

    private static int PassiveLevel(GDictionary skills, string id)
    {
        if (!skills.TryGetValue(id, out var value)) return 0;
        using var spec = value.AsGodotDictionary();
        return SkillLevel(spec);
    }

    internal static double ManeuverCost(int level, double baseCost) => level >= 2 ? 100 : baseCost;
    // Mounted tackles use the carrier's skill, even when the pilot has no tackle.
    private int TackleLevel => mount_info.Count == 0 ? _tackleLevel : WarMeleeController.TackleLevel(mount_info);

    private static double Setting(GDictionary d, string key, double fallback = 0)
        => d.TryGetValue(key, out var v) ? v.AsDouble() : fallback;
    private static string Label(GDictionary d, string key)
        => d.TryGetValue(key, out var v) ? v.AsString() : "";
    private static bool Enabled(GDictionary d, string key)
        => d.TryGetValue(key, out var v) && v.AsBool();

    public void bind_skills(GDictionary passives, GDictionary primary, GDictionary boost,
        GDictionary eject, double evasionCost)
    {
        _passives = passives;
        _primary = primary;
        _boostSpec = boost;
        _ejectSpec = eject;
        _rollLevel = PassiveLevel(passives, "emergency_evasion");
        _tackleLevel = PassiveLevel(passives, "tackle");
        _armorLevel = PassiveLevel(passives, "assault_armor");
        _comboLevel = PassiveLevel(passives, "melee_combo_control");
        _rollCost = ManeuverCost(_rollLevel, evasionCost);
        has_ejection = eject.Count != 0;
        has_actions = has_ejection || primary.Count != 0 || boost.Count != 0 || _canFly ||
            _canTransform || passives.ContainsKey(EvadeTag);
    }

    public void set_system_spec(GDictionary spec)
    {
        current_system = spec;
        BoostSpeedBonus = Setting(spec, "boostSpeedBonus");
        bind_system(spec.Count != 0, Label(spec, "id") == "EXAM", Label(spec, "type"),
            spec.ContainsKey("selfDestruct"), Setting(spec, "hpDrain"), Setting(spec, "stopHp", 0.1),
            Setting(spec, "boostConsumptionMultiplier", 1), Setting(spec, "boostRecoveryMultiplier", 1),
            Setting(spec, "speedMultiplier", 1));
    }

    public void set_flight_spec(GDictionary spec, bool armament)
    {
        flight_ability = spec;
        bind_flight(spec.Count != 0, armament, Setting(spec, "heatPerSecond", 12),
            Setting(spec, "cooldown", 0.5), Setting(spec, "height", 30));
    }

    public void set_transform_spec(GDictionary spec)
    {
        transform_ability = spec;
        _transformDelay = Setting(spec, "cooldown", 0.5);
        bind_transform(spec.Count != 0, Enabled(spec, "deploymentMode"));
    }

    public double action_cost(double amount) => boost_cost(amount, FullBoost ? BoostConsumption : 1);

    public bool can_evade() => mount_info.Count == 0 && _passives != null && _passives.ContainsKey(EvadeTag);
    public bool try_evade()
    {
        if (!evade(_motor.Capacity, _rollCost, _evasionDuration, can_evade(), ActionLocked,
                order_move, Vector2.FromAngle((float)facing))) return false;
        _motor.boost_impulse_pending = false;
        Weapons.clear_pending();
        Weapons.combo = -1;
        return true;
    }

    public bool form_disabled() => form_blocked(mount_info.Count != 0, part_damage.Count != 0);

    // EXAM can end synchronously and replace the equipped hull. The caller
    // presents that transition before invoking drop_damaged_form().
    public bool lost_exam() => _exam && part_damage.ContainsKey(HeadTag);
    public bool drop_damaged_form(bool configured)
    {
        if (part_damage.Count == 0) return false;
        if (charging_id == "EXAM" && part_damage.ContainsKey(HeadTag))
        {
            skill_charge = 0;
            charging_id = "";
        }
        flying = false;
        bool rebuild = transformed || configured;
        transformed = false;
        return rebuild;
    }

    public bool visible_system(GDictionary spec) => Label(spec, "id") != "EXAM" || !part_damage.ContainsKey(HeadTag);
    public bool can_start_system(GDictionary spec, GDictionary config)
    {
        if (spec.Count == 0) return false;
        return system_gate(Label(spec, "id"), Label(spec, "type"), part_damage.ContainsKey(HeadTag),
            Enabled(spec, "permanent"), Label(config, "authored_form"), mount_info.Count != 0 || clash.Count != 0,
            ActionLocked, Weapons.combo >= 0, Weapons.HasJobs, active_system, FullBoost,
            maximum_hp * Setting(spec, "minHp"));
    }

    private void HoldAbility(double delta, bool ejecting)
    {
        var spec = ejecting ? _ejectSpec : order_boost_system ? _boostSpec : _primary;
        using var config = Body.Get(ActorConfig).AsGodotDictionary();
        if (!charge_system(delta, true, ejecting, can_start_system(spec, config),
                Label(spec, "id"), Setting(spec, "chargeSeconds", 1))) return;
        _actionNode.Call(LaunchAbility, spec, IsPurge(spec));
    }

    private static bool IsPurge(GDictionary spec) => Label(spec, "type") is "armor_purge" or "ejection";

    public bool validate_purge(GDictionary spec, GDictionary config)
    {
        string kind = Label(spec, "type");
        return purge_allowed(kind == "ejection", _ejectSpec.Count != 0, kind == "armor_purge",
            config.ContainsKey("authored_form"), Label(config, "authored_form"));
    }

    public void begin_system(GDictionary spec, bool purge, bool authority)
    {
        activate_system(Setting(spec, "duration", purge ? 1.875 : 60), Setting(spec, "cooldown", 30), purge,
            Label(spec, "type") == "overboost", spec.ContainsKey("selfDestruct"), Setting(spec, "heal"),
            maximum_hp, authority);
        if (!purge) ResetWeaponCharge();
    }

    public void restore_purge_hp(GDictionary spec, bool authority)
    {
        if (authority && Label(spec, "type") != "ejection")
            hp = system_heal(hp, maximum_hp, Setting(spec, "heal", 0.25), true);
    }

    private void ResetWeaponCharge()
    {
        Weapons.charge = Weapons.secondary_charge = 0;
        Weapons.charge_slot = Weapons.secondary_charge_slot = -1;
    }

    public bool interrupt_overdrive(GDictionary expired)
    {
        if (Label(expired, "type") != "overdrive" || Enabled(expired, "permanent")) return false;
        Body.Velocity = Vector2.Zero;
        Weapons.clear_pending();
        Weapons.combo = -1;
        ResetWeaponCharge();
        Weapons.switch_remaining = 0;
        reload_remaining = 0;
        return true;
    }
}
