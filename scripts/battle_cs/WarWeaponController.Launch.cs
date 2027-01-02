using System;
using Godot;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// Main-thread boundary for scene-owned dictionaries and effect sockets.
// Simulation decisions below operate on typed values, including restored
// payloads whose owning weapon may already have changed modes.
public partial class WarWeaponController
{
    private static readonly StringName Feedback = "feedback", ShotSignal = "fired",
        WristFire = "show_wrist_fire", Muzzle = "muzzle_position",
        ThrowLead = "_lead_target", Independent = "_independent_landing",
        Legal = "_legal_artillery_target", Allowed = "_module_allowed",
        Charged = "_charged_payload", PlayAttack = "play_attack",
        TurnRate = "_artillery_rate";
    private GArray _plans = null!, _barrels = null!;

    private static bool Flag(GDictionary dictionary, Variant name) =>
        dictionary.TryGetValue(name, out var value) && value.AsBool();

    private static string Text(GDictionary dictionary, Variant name, string fallback = "")
    {
        if (!dictionary.TryGetValue(name, out var value)) return fallback;
        using (value) return value.VariantType == Variant.Type.String ? value.AsString() : fallback;
    }

    private static GDictionary? Child(GDictionary dictionary, Variant name)
    {
        if (!dictionary.TryGetValue(name, out var value)) return null;
        using (value) return value.VariantType == Variant.Type.Dictionary ? value.AsGodotDictionary() : null;
    }

    private static GArray? Items(GDictionary dictionary, Variant name)
    {
        if (!dictionary.TryGetValue(name, out var value)) return null;
        using (value) return value.VariantType == Variant.Type.Array ? value.AsGodotArray() : null;
    }

    private GDictionary Active(int index)
    {
        using var entry = _activeSources[index];
        return entry.AsGodotDictionary();
    }

    private GodotObject Plan(int index)
    {
        using var item = _plans[index];
        return item.AsGodotObject();
    }

    public bool ordered_weapon(GDictionary w)
    {
        if (w.ContainsKey("counter") || w.ContainsKey("irradiation") || w.ContainsKey("melee_stage") ||
            Text(w, "type") is "melee" or "welder") return true;
        using var combos = Items(w, "combos");
        if (combos?.Count > 0) return true;
        using var projectile = Child(w, "projectile");
        if (projectile?.ContainsKey("tether") == true) return true;
        using var extra = Child(w, "delivery");
        return extra != null && Text(extra, "kind") is "flash" or "sonar" or "scan" or "chain" or "wire";
    }

    public bool damage_blocked(int index)
    {
        bool mounted = _state.mount_info.Count != 0;
        var damage = _state.part_damage;
        if (!mounted && _state.shield_hp > 0 && damage.Count == 0) return false;
        if (_slots.Length == 0) return false;
        using var gun = Active(Math.Clamp(index, 0, _slots.Length - 1));
        if (mounted && gun.ContainsKey("mortar") || _state.shield_hp <= 0 && Flag(gun, "requiresIntactShield")) return true;
        if (damage.Count == 0) return false;
        using var required = Items(gun, "requiredParts");
        if (required != null)
            for (int i = 0; i < required.Count; ++i)
            {
                using var part = required[i];
                if (damage.ContainsKey(part)) return true;
            }
        using var choices = Items(gun, "anyParts");
        if (choices == null || choices.Count == 0) return false;
        for (int i = 0; i < choices.Count; ++i)
        {
            using var part = choices[i];
            if (!damage.ContainsKey(part)) return false;
        }
        return true;
    }

    private enum ActionKind { Reject, Dry, Align, Counter, Melee, Ranged }
    private readonly record struct LaunchCheck(bool Enabled, bool Empty, bool Legal,
        bool Artillery, bool Counter, int Stages, Vector2 Position, Vector2 Target, double Facing);

    private static ActionKind ResolveAction(in LaunchCheck job)
    {
        if (!job.Enabled) return ActionKind.Reject;
        if (job.Empty) return ActionKind.Dry;
        if (job.Artillery)
        {
            if (!job.Legal) return ActionKind.Reject;
            if (Math.Abs(Mathf.AngleDifference(job.Facing, job.Position.AngleToPoint(job.Target))) > 0.001)
                return ActionKind.Align;
        }
        if (job.Counter) return ActionKind.Counter;
        return job.Stages > 0 ? ActionKind.Melee : ActionKind.Ranged;
    }

    private void ClearAttackClip()
    {
        var rig = _state.Rig;
        if (rig.attack_clip == "EnterPilot") _state.boarding = false;
        rig.set_attack("", 0.5);
        rig.pose_valid = false;
    }

    public void interrupt_artillery()
    {
        aiming_artillery = -1;
        if (artillery_slot < 0) return;
        artillery_slot = -1;
        artillery_age = channel_remaining = 0;
        clear_pending();
        ClearAttackClip();
    }

    private void TurnArtillery(double dt)
    {
        int index = aiming_artillery;
        using var gun = Active(index);
        using var mortar = Child(gun, "mortar");
        double rate = _scene.Call(TurnRate).AsDouble();
        if (_state.hp <= 0 || _state.stun_remaining > 0 || damage_blocked(index) ||
            mortar == null || !_scene.Call(Legal, mortar, channel_target).AsBool() || rate <= 0)
        {
            interrupt_artillery();
            return;
        }
        double goal = _state.Body.Position.AngleToPoint(channel_target);
        double diff = Mathf.AngleDifference(_state.facing, goal);
        double change = rate * dt;
        _state.facing += Math.Clamp(diff, -change, change);
        _state.Display.Rotation = (float)_state.facing;
        _state.order_aim = Vector2.FromAngle((float)_state.facing);
        if (Math.Abs(Mathf.AngleDifference(_state.facing, goal)) > 0.001) return;
        aiming_artillery = -1;
        _state.order_target = channel_target;
        trigger(index, false, 0, 0);
    }

    // A callback can install a different plan in the editor. Read the slot
    // once at the dispatch boundary and use the same volley builder for both.
    private bool CommitSpecial(int index, GDictionary gun, bool charged, bool empty, out double ready)
    {
        ready = 0;
        if (Flag(gun, "placeholder") || Text(gun, "id") == "none" ||
            !_scene.Call(Allowed, index, gun).AsBool()) return false;
        var rig = _state.Rig;
        if (!empty && index == _state.slot && rig.wrist_until >= 0) rig.stop_wrist_fire();
        using var mortar = Child(gun, "mortar");
        using var counter = Child(gun, "counter");
        using var combos = Items(gun, "combos");
        bool legal = mortar == null || empty || _scene.Call(Legal, mortar, _state.order_target).AsBool();
        var input = new LaunchCheck(true, empty, legal, mortar != null,
            counter != null && Flag(counter, "enabled") && Flag(counter, "active"),
            combos?.Count ?? 0, mortar == null ? default : _state.Body.Position,
            _state.order_target, _state.facing);
        var timing = Timing(index);
        switch (ResolveAction(input))
        {
            case ActionKind.Reject: return false;
            case ActionKind.Dry:
                reload_weapon(index);
                if (!_empty[index].AsBool())
                {
                    using var info = new GDictionary();
                    _actor.EmitSignal(Feedback, _actor, "empty", info);
                    _empty[index] = true;
                }
                return false;
            case ActionKind.Align:
                aiming_artillery = index;
                channel_target = input.Target;
                _state.order_move = default;
                _state.order_aim = Vector2.FromAngle((float)input.Facing);
                _state.order_boost = _state.order_fire = _state.order_secondary = false;
                return true;
            case ActionKind.Counter:
                counter_stance = true;
                rig.state_clip = "Common_Guard_A_L";
                return true;
            case ActionKind.Melee:
                if (IsDashSlot(index) && (_state.boost_exhausted || _state.mount_info.Count != 0 ||
                    _state.tackle_remaining > 0 || _state.evasion > 0)) return false;
                int sequence = 0;
                double time = 0;
                if (timing.Charge > 0)
                {
                    using var stageEntry = timing.Plan.Get("charge_stage");
                    using var stage = stageEntry.AsGodotDictionary();
                    if (stage.Count > 0)
                    {
                        sequence = input.Stages + (charged ? 0 : 1);
                        double held = index == charge_slot ? charge : index == secondary_charge_slot ? secondary_charge : 0;
                        double raised = Number(stage, "chargeReleaseTime", 0);
                        time = charged ? raised : Math.Min(held, raised);
                    }
                }
                begin_melee(index, sequence, time);
                return true;
        }

        using var payload = gun.Duplicate();
        bool wrist = timing.Wrist;
        using var tuning = Child(gun, "tuning");
        if (wrist)
        {
            wrist_active = true;
            int side = _state.part_damage.ContainsKey("leftArm") ? 1 : 0;
            payload["wrist_barrel"] = side;
            _state.Display.Call(WristFire, side, timing.ShootingSpeed);
            rig.wrist_until = rig.clock + ((tuning == null ? 0 : Number(tuning, "windup", 0)) + 0.15) / timing.ShootingSpeed;
        }
        using var guided = guided_target(index);
        payload[Guidance] = guided;
        int station = -1;
        if (timing.Battery is { } bank)
        {
            station = bank.reserve(battery_clock);
            if (station < 0) return false;
        }
        double stop = Number(gun, "stopToFireDuration", 0);
        if (mortar != null)
        {
            artillery_slot = index;
            artillery_age = timing.Start;
            _state.facing = input.Position.DirectionTo(input.Target).Angle();
            _state.Display.Rotation = (float)_state.facing;
            _state.order_aim = Vector2.FromAngle((float)_state.facing);
            channel_remaining = Flag(gun, "locksActions") ? Math.Max(0, Number(mortar, "channel", 3) - artillery_age) : 0;
            channel_target = input.Target;
            payload["runtime_ground_target"] = channel_target;
        }
        else if (stop > 0)
        {
            _state.order_aim = Vector2.FromAngle((float)_state.facing);
            channel_target = _state.Body.Position + _state.order_aim * (float)Math.Max(1, tuning == null ? 1500 : Number(tuning, "range", 1500));
        }
        if (stop > channel_remaining) channel_remaining = stop;
        using var modified = charged ? _scene.Call(Charged, payload) : default;
        using var full = charged ? modified.AsGodotDictionary() : null;
        var shot = full ?? payload;
        if (_state.order_scoped)
        {
            using var projectile = Child(shot, "projectile");
            if (projectile != null && projectile.TryGetValue("scopedSpreadAngle", out var spread))
            {
                using var scoped = projectile.Duplicate();
                scoped["spreadAngle"] = spread.AsDouble();
                shot["projectile"] = scoped;
            }
        }
        ready = Math.Max(timing.Cooldown, channel_remaining);
        SetCooldown(index, ready);
        string clip = Text(shot, "clip");
        if (!wrist && clip.Length != 0) _state.Display.Call(PlayAttack, clip, timing.ShootingSpeed);
        var burst = new Burst(timing.Times, mortar != null || Text(gun, "type") == "welder",
            timing.Barrels.Length != 0, timing.Charge > 0);
        Schedule(index, shot, station, burst);
        return true;
    }
}
