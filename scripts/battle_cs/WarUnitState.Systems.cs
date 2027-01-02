using Godot;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// The catalog and replicated rows are scene inputs. Persist exactly one
// live spec per role, including the source spec of an irreversible purge.
public partial class WarUnitState
{
    public GDictionary current_system { get; private set; } = new();
    public GDictionary flight_ability { get; private set; } = new();
    public GDictionary transform_ability { get; private set; } = new();
    public GDictionary detonation_payload { get; set; } = new();
    public GDictionary primary_ability => _primary;
    public GDictionary boost_ability => _boostSpec;
    public GDictionary eject_ability => _ejectSpec;
    private double _transformDelay = 0.5;
    private static readonly StringName SystemVisual = "_system_visual", FinishSystem = "finish_system";

    private static GDictionary ResolveSkill(GDictionary source, string role)
    {
        if (!source.TryGetValue(role, out var entry)) return new();
        using (entry) return entry.AsGodotDictionary();
    }

    public void install_skills(Variant specs, GDictionary sources, GDictionary roles, GDictionary model,
        double cost)
    {
        sources.Clear();
        roles.Clear();
        using var rows = specs.AsGodotArray();
        string first = "";
        for (int i = 0, n = rows.Count; i < n; ++i)
        {
            using var value = rows[i];
            using var skill = value.AsGodotDictionary();
            string kind = Label(skill, "type");
            sources[Label(skill, "id")] = value;
            if (!roles.ContainsKey(kind)) roles[kind] = value;
            if (first.Length == 0 && kind is "overdrive" or "overboost" or "fullboost" or "armor_purge")
                first = kind;
        }
        set_flight_spec(ResolveSkill(roles, "flight"), Enabled(model, "flight_armament"));
        set_transform_spec(ResolveSkill(roles, "transform"));
        // The source may still be playing on a late snapshot. Include it
        // for lookup only, never among the new form's executable skills.
        if (model.TryGetValue("purge_source", out var old))
        {
            using var prior = old.AsGodotDictionary();
            sources[Label(prior, "id")] = old;
        }
        bind_skills(sources, ResolveSkill(roles, first),
            ResolveSkill(roles, roles.ContainsKey("fullboost") ? "fullboost" : "overboost"),
            ResolveSkill(roles, "ejection"), cost);
        if (current_system.Count > 0) sources[Label(current_system, "id")] = current_system;
    }

    public double system_speed() => SystemSpeed;
    public double system_bonus(string kind)
    {
        if (!current_system.TryGetValue("attackBonus", out var bonus)) return 0;
        using var values = bonus.AsGodotDictionary();
        return Setting(values, kind);
    }

    public GDictionary display_system(bool boostOnly)
    {
        var spec = boostOnly ? _boostSpec : _primary;
        return visible_system(spec) ? spec : new();
    }

    public void damaged_form(GDictionary config)
    {
        if (lost_exam()) _actionNode.Call(FinishSystem);
        if (drop_damaged_form(Enabled(config, "transformed"))) Body.Call("change_form", false);
    }

    public void replicate_ability(string id, bool purged)
    {
        if (Label(current_system, "id") == id) return;
        bool previousForm = current_system.ContainsKey("form");
        set_system_spec(ResolveSkill(_passives, id));
        // Rebinding the model must already see the incoming active spec.
        if (!purged && (previousForm || current_system.ContainsKey("form")))
            _actionNode.Call(SystemVisual, current_system);
        using var payload = ResolveSkill(current_system, "selfDestruct");
        detonation_payload = payload.Duplicate();
    }

    public void start_ability(GDictionary spec, bool authority, GDictionary config)
    {
        set_system_spec(spec);
        begin_system(spec, false, authority);
        if (spec.TryGetValue("selfDestruct", out var entry))
        {
            using var payload = entry.AsGodotDictionary();
            detonation_payload = payload.Duplicate(true);
        }
        if (Enabled(spec, "permanent")) config["authored_form"] = Label(spec, "id");
        if (spec.ContainsKey("form")) _actionNode.Call(SystemVisual, spec);
    }

    public GDictionary consume_detonation()
    {
        var payload = detonation_payload.Duplicate(true);
        detonation_payload.Clear();
        return payload;
    }

    public void close_ability(bool dead)
    {
        bool restore = current_system.ContainsKey("form");
        // A negative value travels in the existing signed skill timer, but only
        // successful parts service can clear it. HADES starts its full cooldown
        // even when low HP ends the effect early.
        if (!dead && Label(current_system, "type") == "overdrive")
        {
            if (Enabled(current_system, "requiresPartRepair")) skill_cooldown = -1;
            else if (Label(current_system, "id") == "HADES") skill_cooldown = Setting(current_system, "cooldown");
        }
        set_system_spec(new());
        end_system(dead);
        if (dead) detonation_payload.Clear();
        if (restore)
        {
            using var empty = new GDictionary();
            _actionNode.Call(SystemVisual, empty);
        }
    }

    public void complete_system_repair()
    {
        if (skill_cooldown < 0) skill_cooldown = 0;
    }
}
