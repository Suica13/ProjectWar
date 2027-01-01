using System;
using Godot;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarWeaponController
{
    private static readonly StringName BoostInfo = "_lunge_limits";
    public long serial { get; set; }

    private readonly record struct Lunge(double Heat, bool Overheated);
    private static Lunge ApplyLunge(double heat, double cost, double capacity, bool protectedBoost)
    {
        double next = Math.Min(capacity, heat + cost);
        return new(next, next >= capacity && !protectedBoost);
    }

    private void ClearSpecialStage()
    {
        using var empty = new GDictionary();
        special_stage = empty;
    }

    public void begin_melee(int index, int number, double prepared)
    {
        _state.invulnerable = 0;
        using var gun = Active(index);
        ClearSpecialStage();
        combo = number;
        combo_slot = index;
        combo_age = prepared;
        combo_buffered = false;
        ++serial;
        using var stage = current_stage();
        using var shot = gun.Duplicate();
        using var source = Child(stage, "damageComponents") ?? Child(gun, "damageComponents");
        using var damage = source?.Duplicate(true) ?? new GDictionary();
        shot["damageComponents"] = damage;
        bool charged = stage.ContainsKey("chargeReleaseTime");
        if (charged)
        {
            double sum = 0;
            foreach (var pair in damage) sum += pair.Value.AsDouble();
            shot["damage"] = sum;
            shot["damagePerShot"] = sum;
            using var original = Child(gun, "damageProfile");
            using var profile = original?.Duplicate(true) ?? new GDictionary();
            using var direct = Child(profile, "direct") ?? new GDictionary();
            direct["components"] = damage;
            direct["dp"] = Number(stage, "dpDamage", 0);
            profile["direct"] = direct;
            shot["damageProfile"] = profile;
        }
        using var hits = new GDictionary();
        shot["melee_stage"] = stage;
        shot["hit_ids"] = hits;
        shot["attack_id"] = serial;
        bool lunge = (number == 0 || charged) && _state.boosting && !Flag(gun, "actionWeapon");
        shot["boost_lunge"] = lunge;
        melee_payload = shot;
        if (lunge)
        {
            using var limits = _scene.Call(BoostInfo, Number(gun, "boostLungeHeat", 10));
            var spec = limits.AsFloat64Array();
            var result = ApplyLunge(_state.boost_heat, spec[0], spec[1], spec[2] != 0);
            _state.boost_heat = result.Heat;
            if (result.Overheated)
            {
                _state.boost_exhausted = true;
                _state.boosting = false;
                _state.Motor.boost_cooldown = 0.1;
            }
        }
        _state.Rig.attack_rate = Number(stage, "playbackRate", 1);
        _state.Display.Call(PlayAttack, Text(stage, "clip", Text(gun, "clip", "Common_Melee_A")));
        using var effects = Items(stage, "swingEffects") ?? new Godot.Collections.Array();
        using var feedback = new GDictionary { ["effects"] = effects, ["weapon"] = gun };
        _actor.EmitSignal(Feedback, _actor, "meleeSwing", feedback);
    }

    private void FinishStrike()
    {
        if (special_stage.Count == 0)
        {
            using var stage = current_stage();
            using var gun = Active(combo_slot);
            if (_state.Rig.attack_clip == Text(stage, "clip", Text(gun, "clip", "Common_Melee_A")))
                ClearAttackClip();
        }
        ClearSpecialStage();
        _state.Rig.attack_rate = 1;
    }
}
