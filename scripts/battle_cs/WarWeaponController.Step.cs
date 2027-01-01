using System;
using System.Collections.Generic;
using Godot;
using GArray = Godot.Collections.Array;

namespace ProjectWar.Battle;

// A single owner of weapon timelines. Network correction and editor scripts
// write these exact properties. No import/export of a shadow actor per step.
public partial class WarWeaponController
{
    private WarUnitState _state = null!;
    public Godot.Collections.Dictionary special_stage { get; set; } = new();
    public Godot.Collections.Dictionary melee_payload { get; set; } = new();
    public Vector2 channel_target { get; set; }
    public double stream_heading { get; set; } = double.PositiveInfinity;
    private int _tool;
    private readonly List<int> _candidates = new(4);
    private readonly record struct Handling(bool WristAuto, bool Irradiation,
        bool Guided, double Channel, double Recovery, bool ChargePose, bool FixedBarrels);
    private Handling[] _handling = [];

    private Node _actor = null!;
    private static readonly StringName Publish = "publish_weapon_state", BindColumns = "_bind_columns", Activate = "activate_slot",
        LockTarget = "_update_lock", Turn = "_turn_artillery",
        ClearAttack = "_clear_attack", ReloadStarted = "_reload_started",
        ChargeFeedback = "_charge_feedback", DamageBlocked = "damage_blocked",
        CommitTrigger = "_commit_trigger", BeginMelee = "_begin_melee", StrikeHit = "_strike_hit",
        FinishMelee = "_finish_melee", CancelBroken = "cancel_broken_weapons",
        ClearSpecial = "_clear_special";
    private static readonly Variant Remaining = "remaining", SlotKey = "slot", Payload = "payload",
        HeatKey = "heat", PerShot = "perShot", SymmetricWrist = "symmetricWrist";

    private void ResetInputs(int count)
    {
        _handling = new Handling[count];
        _orderedSlots = new bool[count];
        _hasOrderedPayload = false;
        _mainMode = new Buttons[count];
        _subMode = new Buttons[count];
        _candidates.Clear();
        battery_clock = supply_elapsed = switch_remaining = channel_remaining = artillery_age = 0;
        artillery_slot = aiming_artillery = charge_slot = secondary_charge_slot = combo = combo_slot = -1;
        primary_held = secondary_held = wrist_active = combo_buffered = counter_stance = false;
        charge = secondary_charge = combo_age = 0;
    }

    public void define_handling(int index, bool wristAuto, bool irradiation, bool guided,
        double channel, double recovery, bool chargePose, bool fixedBarrels)
    {
        _handling[index] = new Handling(wristAuto, irradiation, guided, channel, recovery, chargePose, fixedBarrels);
        CompileButtons(index);
    }

    public int[] reload_queue() => _candidates.ToArray();
    public void queue_reload(int index) => _candidates.Add(index);

    // Slot selection lives on the loadout. Read held inputs and the job
    // queue here, without round-tripping each flag through the scene.
    private Vector3I Refresh()
    {
        _timesVerified = false;
        EnsureColumns();
        Work work = 0;
        if (_state.order_fire) work |= Work.Main;
        if (_state.order_secondary) work |= Work.Sub;
        if (_state.clash.Count != 0) work |= Work.Clash;
        if (_state.carrying) work |= Work.Carry;
        if (special_stage.Count != 0) work |= Work.Special;
        if (HasJobs) work |= Work.HasJobs;
        return new(_state.slot, _state.secondary_slot, (int)work);
    }

    private static bool Has(Vector3I command, Work flag) => (command.Z & (int)flag) != 0;

    internal bool HoldingTool => _tool >= 0 && _state.slot == _tool;
    internal bool HasJobs => JobCount != 0;
    internal bool Channeling => channel_remaining > 0 || Constrained(Restraint.Move);
    public bool attacking => combo >= 0 || charge_slot >= 0 || secondary_charge_slot >= 0 || HasJobs;
    public bool channeling() => Channeling;
    public bool blocked(bool specialOrClash, bool pending) =>
        aiming_artillery >= 0 || channel_remaining > 0 || specialOrClash ||
        (pending && Constrained(Restraint.Move | Restraint.Hammer));

    private bool Blocked(Vector3I command) =>
        blocked(Has(command, Work.Special | Work.Clash), Has(command, Work.HasJobs));

    // Owner hand-off may select an unequipped slot directly. Enrol that slot
    // before its first shot so the next frame also advances its timers.
    private void ActivateIfHidden(int index)
    {
        if (!_equipped[index]) _scene.Call(Activate, index);
    }

    public bool select(int index, bool offhand, double delay)
    {
        var command = Refresh();
        if ((uint)index >= (uint)_slots.Length || _state.stun_remaining > 0 ||
            (offhand ? index == command.Y : index == command.X || combo >= 0) || Blocked(command)) return false;
        if (offhand)
        {
            secondary_charge = 0;
            secondary_charge_slot = -1;
        }
        else
        {
            switch_remaining = delay;
            charge = 0;
            charge_slot = -1;
            counter_stance = false;
        }
        SetCooldown(index, Math.Max(delay, ReadyAt(index)));
        return true;
    }

    public void reload_weapon(int index) => TryReload(index, Refresh());

    // GDScript resolves mode-specific mounts and authored part alternatives
    // only if an actual constraint may be active. These references follow
    // in-place damage and dictionary replacement from authoritative snapshots.
    private bool MountBlocked(int index) =>
        (_state.shield_hp <= 0 || _state.part_damage.Count != 0 || _state.mount_info.Count != 0) &&
        _scene.Call(DamageBlocked, index).AsBool();

    private void TryReload(int index, Vector3I command)
    {
        if (Blocked(command)) return;
        ActivateIfHidden(index);
        if (MountBlocked(index) || !BeginReload(index)) return;
        _timesVerified = false;
        _scene.Call(ReloadStarted, index);
    }

    // Both the authoritative roster and standalone actors enter here.
    // The presentation receives one final slot, never a partial trigger state.
    public void advance(double delta)
    {
        int visible = Step(delta);
        if (visible >= 0) _actor.Call(Publish, visible);
    }

    internal int Step(double delta)
    {
        var sample = Sample();
        return Commit(delta, sample, Resolve(sample, delta));
    }

    private int Commit(double delta, in Inputs sample, in Orders orders)
    {
        if (!Tick(delta, sample, orders)) return -1;
        int visible = combo >= 0 ? combo_slot : _state.slot;
        if ((uint)secondary_charge_slot < (uint)_handling.Length && _handling[secondary_charge_slot].ChargePose)
            visible = secondary_charge_slot;
        return visible;
    }

    private bool Tick(double delta, in Inputs sample, in Orders orders)
    {
        ++_steps;
        var command = Refresh();
        battery_clock = battery_clock == sample.Battery ? orders.Battery : battery_clock + delta;
        if (wrist_active) wrist_active = Has(command, Work.HasJobs) && wrist_busy();
        if (Has(command, Work.Clash))
        {
            primary_held = Has(command, Work.Main);
            secondary_held = Has(command, Work.Sub);
            return false;
        }

        if (switch_remaining != 0) switch_remaining = switch_remaining == sample.Switching
            ? orders.Switching : Math.Max(0, switch_remaining - delta);
        if (artillery_slot >= 0)
        {
            artillery_age += delta;
            if (artillery_age >= _handling[artillery_slot].Channel || _state.hp <= 0 || _state.stun_remaining > 0)
            {
                artillery_slot = -1;
                _scene.Call(ClearAttack);
            }
        }
        if (channel_remaining != 0) channel_remaining = channel_remaining == sample.Channel
            ? orders.Channel : Math.Max(0, channel_remaining - delta);
        int main = command.X, sub = command.Y;
        if (_handling[main].Guided) _scene.Call(LockTarget, main, delta);
        if (sub >= 0 && _handling[sub].Guided) _scene.Call(LockTarget, sub, delta);

        if (AdvanceClocks(delta, command, out double beforeMain, out double beforeSub)) command = Refresh();
        if (Has(command, Work.Carry)) return false;
        if (aiming_artillery >= 0)
        {
            _scene.Call(Turn, delta);
            return false;
        }

        _timesVerified = true;
        if (_state.stun_remaining > 0)
        {
            if (Has(command, Work.HasJobs)) clear_pending();
            channel_remaining = charge = secondary_charge = 0;
            combo = charge_slot = secondary_charge_slot = -1;
            counter_stance = false;
            if (Has(command, Work.Special))
            {
                _timesVerified = false;
                _scene.Call(ClearSpecial);
            }
        }
        else
        {
            if (combo >= 0)
            {
                _timesVerified = false;
                if (step_melee(delta, Has(command, Work.Special))) command = Refresh();
            }
            if (Has(command, Work.HasJobs) && AdvanceVolley(delta)) command = Refresh();
            // Delayed rounds can empty a magazine while the last job still
            // owns the action lock. Retry after removal, before new inputs.
            for (int j = 0; j < _candidates.Count; ++j)
            {
                int i = _candidates[j];
                if ((GateAt(i) & WeaponGate.AutoReload) != 0)
                {
                    TryReload(i, command);
                    command = Refresh();
                }
            }
            if (Has(command, Work.Main | Work.Sub) || primary_held || secondary_held ||
                charge_slot >= 0 || secondary_charge_slot >= 0)
            {
                var request = Reconcile(command, sample, orders.Actions);
                if (request != Request.None)
                    command = Dispatch(command, request, delta, beforeMain, beforeSub);
            }
        }

        primary_held = Has(command, Work.Main) && !wrist_active;
        secondary_held = Has(command, Work.Sub);
        return true;
    }

    // At commit the payload may be a corrected copy. Inspect the actual job,
    // not the weapon currently selected. Wrist and paired mounts must choose
    // their barrel before paying, and charged payloads can override heat.
    private enum Discharge { Cancel, AtMuzzle, Paid }

    private Discharge PrepareJob(int index, Variant data)
    {
        if ((uint)index >= (uint)_slots.Length) return Discharge.Cancel;
        if (_handling[index].FixedBarrels || _slots[index].Wrist)
            return Discharge.AtMuzzle;
        if (!can_discharge(index)) return Discharge.Cancel;
        using var payload = data.AsGodotDictionary();
        if (payload.TryGetValue(SymmetricWrist, out var wrist) && wrist.AsBool()) return Discharge.AtMuzzle;
        double heat = double.NaN;
        if (payload.TryGetValue(HeatKey, out var thermal))
        {
            using (thermal)
            {
                if (thermal.VariantType == Variant.Type.Dictionary)
                {
                    using var spec = thermal.AsGodotDictionary();
                    heat = Number(spec, PerShot, 30);
                }
            }
        }
        return SpendRound(index, heat) ? Discharge.Paid : Discharge.Cancel;
    }

    public bool can_discharge(int index)
    {
        if (_state.hp <= 0 || _state.guarding) return false;
        if (!_timesVerified)
        {
            EnsureColumns();
            ReadClockEdits();
        }
        return !_times[index].Locked && !MountBlocked(index);
    }

    private Vector3I Dispatch(Vector3I command, Request request, double delta, double beforeMain, double beforeSub)
    {
        int main = command.X, sub = command.Y;
        // A broken wrist can release the main hand on the same frame.
        if ((request & Request.Wrist) != 0 && Fire(sub, false, 0, 0, command))
            command = Refresh();

        if (!wrist_active)
        {
            if ((request & Request.Charge) != 0)
            {
                if (AdvanceCharge(main, false, delta, command)) command = Refresh();
            }
            else if ((request & Request.Main) != 0)
            {
                if (combo >= 0)
                {
                    if (!primary_held && combo_slot == main) combo_buffered = true;
                }
                else if (Fire(main, false, beforeMain, delta, command)) command = Refresh();
            }
        }
        if ((request & Request.ChargeSub) != 0)
        {
            if (AdvanceCharge(sub, true, delta, command)) command = Refresh();
        }
        else if ((request & Request.Offhand) != 0 && Has(command, Work.Sub) && Fire(sub, false, beforeSub, delta, command))
            command = Refresh();
        return command;
    }

    private bool AdvanceCharge(int index, bool offhand, double delta, Vector3I command)
    {
        bool down = Has(command, offhand ? Work.Sub : Work.Main);
        int slot = offhand ? secondary_charge_slot : charge_slot;
        double elapsed = offhand ? secondary_charge : charge;
        ref readonly Slot plan = ref _slots[index];
        var gate = GateAt(index);
        if (down && plan.Ranged && (gate & WeaponGate.Waiting) != 0) return false;
        double result = ChargeInput(index, slot, elapsed, delta, down, combo >= 0, _state.guarding,
            _state.hp <= 0, !plan.Ranged && Blocked(command), MountBlocked(index),
            _handling[index].Irradiation, gate);
        if (result == Keep) return false;
        bool notified = false;
        if (result < 0)
        {
            // Commit before clearing elapsed so a charged strike resumes the held pose.
            if (result != Cancel) notified = Fire(index, result == ReleaseFull, 0, 0, command);
            slot = -1;
            elapsed = 0;
        }
        else
        {
            if (slot != index)
            {
                notified = true;
                _timesVerified = false;
                _scene.Call(ChargeFeedback, index, false);
                slot = index;
                elapsed = 0;
            }
            if (elapsed < plan.Charge && result >= plan.Charge)
            {
                notified = true;
                _timesVerified = false;
                _scene.Call(ChargeFeedback, index, true);
            }
            elapsed = result;
        }
        if (offhand) { secondary_charge_slot = slot; secondary_charge = elapsed; }
        else { charge_slot = slot; charge = elapsed; }
        return notified;
    }

    public bool trigger(int index, bool charged, double previous, double delta) =>
        Fire(index, charged, previous, delta, Refresh());

    private bool Fire(int index, bool charged, double previous, double delta, Vector3I command)
    {
        ActivateIfHidden(index);
        bool fired = false;
        double remainder = 0;
        for (;;)
        {
            // Ordinary held fire is usually still cooling. Avoid inspecting
            // every live volley payload for a lock until this slot is due.
            if (combo >= 0) return fired;
            double carry = TriggerRound(index, index == command.X, wrist_active, charge_slot >= 0,
                Has(command, Work.HasJobs), _state.hp <= 0 || _state.stun_remaining > 0 || _state.guarding,
                index == _tool, previous, delta, switch_remaining);
            if (carry == -1 || Blocked(command)) return fired;
            if (carry == -2 && (_gates[index] & WeaponGate.Reload) == 0 && _empty[index].AsBool())
                return fired;
            if (MountBlocked(index)) return fired;
            if (!BeginTrigger(index, charged, carry == -2, out double ready)) return fired;
            if (fired) carry = remainder;
            fired = true;
            if ((uint)index >= (uint)_slots.Length) return true;
            if (ready <= 0) return true;
            if (carry <= 0)
            {
                SetCooldown(index, ready);
                return true;
            }
            SetCooldown(index, Math.Max(0, ready - carry));
            if (ready > carry) return true;
            // Catch up as many full rounds as fit the leftover cooldown.
            previous = 0;
            remainder = carry - ready;
            charged = false;
            command = Refresh();
        }
    }

    public bool step_melee(double delta, bool special)
    {
        if (combo < 0) return false;
        if (MountBlocked(combo_slot))
        {
            _scene.Call(CancelBroken);
            return true;
        }
        _state.invulnerable = 0;
        combo_age += delta;
        int actions;
        if (special)
        {
            actions = SpecialActions(special_stage, combo_age);
        }
        else actions = MeleeActions(combo_slot, combo, combo_age, combo_buffered);
        if ((actions & 1) != 0) _scene.Call(StrikeHit);
        if ((actions & 2) != 0) _scene.Call(BeginMelee, combo_slot, combo + 1);
        else if ((actions & 4) != 0)
        {
            _scene.Call(FinishMelee);
            SetCooldown(combo_slot, _handling[combo_slot].Recovery);
            combo = -1;
        }
        return actions != 0;
    }
}
