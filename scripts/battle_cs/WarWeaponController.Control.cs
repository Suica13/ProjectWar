using System;
using Godot;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarWeaponController
{
    // Lock references stay live for remote ownership transfer. Only the
    // scene adapter resolves visibility and obstruction against its map.
    private GArray _targets = null!, _progress = null!;
    public GArray lock_targets
    {
        get => _targets;
        set { if (_targets != value) { _targets?.Dispose(); _targets = value; } }
    }
    public GArray lock_progress
    {
        get => _progress;
        set { if (_progress != value) { _progress?.Dispose(); _progress = value; } }
    }
    private static readonly StringName Seek = "_find_lock", WristSide = "wrist_barrel";
    private void ResetLock(int slot)
    {
        lock_targets[slot] = default;
        lock_progress[slot] = 0.0;
    }

    private void Notify(string name)
    {
        using var details = new GDictionary();
        _actor.EmitSignal(Feedback, _actor, name, details);
    }

    private static double NextLock(bool sameTarget, bool acquired, double current, double delta, double duration) =>
        acquired ? Math.Min(1.0, (sameTarget ? current : 0.0) + delta / duration) : 0;

    public void update_lock(int index, double delta, double duration)
    {
        if (duration <= 0) return;
        if (_state.guarding || _state.stun_remaining > 0 || reload_time(index) > 0 ||
            index == _state.slot && switch_remaining > 0 || damage_blocked(index))
        {
            ResetLock(index);
            return;
        }
        using var target = _scene.Call(Seek, index);
        if (target.VariantType == Variant.Type.Bool) return; // No battlefield in this preview.
        using var old = lock_targets[index];
        bool same = old.VariantType == target.VariantType &&
            (target.VariantType == Variant.Type.Nil || old.AsGodotObject() == target.AsGodotObject());
        double start = lock_progress[index].AsDouble();
        double next = NextLock(same, target.VariantType != Variant.Type.Nil, start, delta, duration);
        if (!same) lock_targets[index] = target;
        if (start != next) lock_progress[index] = next;
        if ((!same || start < 1) && next >= 1) Notify("missileLockReady");
    }

    internal int CounterSlot(GArray slots)
    {
        foreach (var raw in slots)
        {
            int index = raw.AsInt32();
            using var gun = Active(index);
            if (Text(gun, "type") == "melee" && gun.ContainsKey("clashFinish") && !damage_blocked(index))
                return index;
        }
        return damage_blocked(_state.slot) ? -1 : _state.slot;
    }

    internal void CancelClashReloads()
    {
        EnsureColumns();
        ReadClockEdits();
        for (int i = 0; i < _slots.Length; ++i)
            if (_times[i].Reload != 0) StoreClock(i, _times[i] with { Reload = 0 });
    }

    internal void ResetForClash()
    {
        combo = -1;
        using var blank = new GDictionary();
        using var payload = new GDictionary();
        special_stage = blank;
        melee_payload = payload;
        clear_pending();
        charge = 0;
        charge_slot = -1;
        combo_buffered = false;
    }

    public void interrupt_wrist()
    {
        _state.Rig.stop_wrist_fire();
        if (!wrist_active) return;
        if (HasJobs) cancel_wrist_rounds();
        wrist_active = false;
    }

    public void cancel_broken()
    {
        var rig = _state.Rig;
        if ((wrist_active || rig.wrist_until >= 0) && _state.part_damage.ContainsKey(
            _state.Display.Get(WristSide).AsInt32() == 0 ? "leftArm" : "rightArm")) interrupt_wrist();
        if (artillery_slot >= 0 && damage_blocked(artillery_slot)) interrupt_artillery();
        if (HasJobs) cancel_broken_rounds();
        if (charge_slot >= 0 && damage_blocked(charge_slot))
        {
            charge_slot = -1;
            charge = 0;
        }
        if (secondary_charge_slot >= 0 && damage_blocked(secondary_charge_slot))
        {
            secondary_charge_slot = -1;
            secondary_charge = 0;
        }
        if (combo >= 0 && damage_blocked(combo_slot))
        {
            combo = -1;
            ClearSpecialStage();
            combo_buffered = false;
            rig.attack_rate = 1;
        }
        if (damage_blocked(_state.slot))
        {
            counter_stance = false;
            ClearAttackClip();
            channel_remaining = 0;
        }
        EnsureColumns();
        ReadClockEdits();
        foreach (int index in _enabled)
        {
            if (!damage_blocked(index)) continue;
            ResetLock(index);
            StoreClock(index, _times[index] with { Reload = 0 });
        }
    }

    public void choose_slot(int index, bool offhand)
    {
        if ((uint)index >= (uint)_slots.Length) return;
        using var gun = Active(index);
        if (!offhand && (Flag(gun, "disabled") || Flag(gun, "placeholder"))) return;
        using var tuning = Child(gun, "tuning");
        double fallback = offhand ? 0.1 : 0.2;
        if (!select(index, offhand, tuning == null ? fallback : Number(tuning, "switchTime", fallback))) return;
        if (offhand)
        {
            if (wrist_active) interrupt_wrist();
            _state.secondary_slot = index;
            if (_publicJobs != null)
            {
                // Preserve the previously published alias, as Array.filter did.
                var next = new GArray();
                for (int i = 0; i < _publicJobs.Count; ++i)
                {
                    using var job = ExposedJob(i);
                    if (job.ContainsKey(Station) || Number(job, SlotKey, -1) == _state.slot) next.Add(job);
                }
                jobs = next;
            }
            else if (HasJobs) retain_main_rounds(_state.slot);
        }
        else
        {
            _state.slot = index;
            ClearAttackClip();
            _state.Rig.attack_time = 0;
            _state.Rig.attack_rate = 1;
            ActivateIfHidden(index);
        }
        ResetLock(index);
        Notify(!offhand && Text(gun, "type") == "melee" ? "switchMelee" : "switchRanged");
    }

    public void begin_special(int index, GDictionary source, GArray mainSlots, bool push,
        double multiplier, double dpMultiplier)
    {
        _state.invulnerable = 0;
        using var stage = source.Duplicate(true);
        if (push) stage["clip"] = "Common_Push_A";
        combo = 0;
        combo_slot = index;
        combo_age = 0;
        combo_buffered = false;
        ++serial;
        special_stage = stage;
        counter_stance = false;
        int baseSlot = index;
        for (int n = 0; n < mainSlots.Count; ++n)
        {
            int i = mainSlots[n].AsInt32();
            using var candidate = Active(i);
            if (Text(candidate, "type") != "melee") continue;
            baseSlot = i;
            break;
        }
        using var gun = Active(baseSlot);
        using var current = Active(index);
        using var payload = current.Duplicate(true);
        using var hits = new GDictionary();
        payload["melee_stage"] = stage;
        payload["hit_ids"] = hits;
        payload["special_finisher"] = true;
        payload["attack_id"] = serial;
        using var components = new GDictionary();
        using var original = Child(stage, "damageComponents") ?? Child(gun, "damageComponents");
        if (original != null)
            foreach (var pair in original) components[pair.Key] = pair.Value.AsDouble() * multiplier;
        payload["damageComponents"] = components;
        using var native = Child(gun, "nativePayload");
        double dp = Number(stage, "dpDamage", native == null ? 0 : Number(native, "DpDamage", 0));
        using var direct = new GDictionary { ["dp"] = dp * dpMultiplier };
        using var profile = new GDictionary { ["direct"] = direct };
        payload["damageProfile"] = profile;
        melee_payload = payload;
        _state.Rig.attack_rate = Number(stage, "playbackRate", 1);
        _state.Display.Call(PlayAttack, Text(stage, "clip", "Common_Melee_F"));
        using var effects = Items(stage, "swingEffects") ?? new GArray();
        using var info = new GDictionary { ["effects"] = effects, ["weapon"] = gun };
        _actor.EmitSignal(Feedback, _actor, "meleeSwing", info);
    }
}
