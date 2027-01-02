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

    // A combo step is one contact per target. The two weapons in a simultaneous
    // swing share that contact. Compile its totals once for units, structures,
    // strategic devices and owner-reported hits, without changing the source.
    private static void SetStrikeDamage(GDictionary shot, GDictionary gun, GDictionary stage,
        double multiplier = 1, double dpMultiplier = 1)
    {
        using var source = Child(stage, "damageComponents") ?? Child(gun, "damageComponents");
        using var components = new GDictionary();
        double strikes = Number(stage, "strikes", 1);
        double sum = 0;
        if (source != null)
            foreach (var pair in source)
            {
                double amount = pair.Value.AsDouble() * multiplier * strikes;
                components[pair.Key] = amount;
                sum += amount;
            }
        using var native = Child(gun, "nativePayload");
        double dp = Number(stage, "dpDamage", native == null ? 0 : Number(native, "DpDamage", 0));
        using var direct = new GDictionary { ["components"] = components, ["dp"] = dp * dpMultiplier * strikes };
        using var profile = new GDictionary { ["direct"] = direct };
        shot["damage"] = sum;
        shot["damagePerShot"] = sum;
        shot["damageComponents"] = components;
        shot["damageProfile"] = profile;
    }

    private bool ConsumeLungeHeat(double cost)
    {
        using var limits = _scene.Call(BoostInfo, cost);
        var spec = limits.AsFloat64Array();
        var result = ApplyLunge(_state.boost_heat, spec[0], spec[1], spec[2] != 0);
        _state.boost_heat = result.Heat;
        if (result.Overheated) _state.boost_exhausted = true;
        return result.Overheated;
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
        if (DashSpeed > 0)
        {
            ConsumeLungeHeat(Number(gun, "boostCost", 50));
            using var empty = new GDictionary();
            melee_payload = empty;
            _state.Display.Call(PlayAttack, Text(stage, "clip"), 1.0);
            Notify("boostStart");
            return;
        }
        using var shot = gun.Duplicate();
        SetStrikeDamage(shot, gun, stage);
        bool charged = stage.ContainsKey("chargeReleaseTime");
        using var hits = new GDictionary();
        shot["melee_stage"] = stage;
        shot["hit_ids"] = hits;
        if (Number(stage, "spinDegrees", 0) != 0)
        {
            using var leftHits = new GDictionary();
            shot["left_hit_ids"] = leftHits;
        }
        shot["attack_id"] = serial;
        bool lunge = (number == 0 || charged) && _state.boosting && !Flag(gun, "actionWeapon");
        shot["boost_lunge"] = lunge;
        melee_payload = shot;
        if (lunge && ConsumeLungeHeat(Number(gun, "boostLungeHeat", 25)))
        {
            _state.boosting = false;
            _state.Motor.boost_cooldown = 0.1;
        }
        _state.Display.Call(PlayAttack, Text(stage, "clip", Text(gun, "clip", "Common_Melee_A")),
            Number(stage, "playbackRate", 1));
        using var effects = Items(stage, "swingEffects") ?? new Godot.Collections.Array();
        using var feedback = new GDictionary { ["effects"] = effects, ["weapon"] = gun };
        _actor.EmitSignal(Feedback, _actor, "meleeSwing", feedback);
    }

    // Use the full swept arc, including the last fraction of a tick that
    // crosses the end of the hit window. Facing stays under player control.
    private void EmitSweep(in Strike strike, double previous)
    {
        double start = Math.Max(previous, strike.Start);
        double end = Math.Min(combo_age, strike.End);
        double bearing = _state.facing + strike.SpinOffset + strike.SpinRate * ((start + end) * .5 - strike.Start);
        melee_payload["spin_half_arc"] = Math.Abs(strike.SpinRate) * (end - start) * .5;
        _actor.EmitSignal(ShotSignal, _actor, _state.Body.Position, Vector2.FromAngle((float)bearing), melee_payload);
    }

    private void FinishStrike()
    {
        // Do not carry dash velocity into ordinary ground or zero-g inertia.
        if (DashSpeed > 0)
        {
            _state.Body.Velocity = Vector2.Zero;
            _state.boosting = false;
        }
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
