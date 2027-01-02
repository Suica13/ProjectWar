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
    // Keep an independent managed wrapper for the same live dictionary.
    // A just-built payload is commonly disposed by its producer after the
    // callback. Its script alias must still refer to this exact dictionary.
    private Godot.Collections.Dictionary _specialStage = new(), _meleePayload = new();
    private Godot.Collections.Dictionary ShareCombatView(int column, Godot.Collections.Dictionary value)
    {
        presentation[column] = value;
        using var stored = presentation[column];
        return stored.AsGodotDictionary();
    }
    public Godot.Collections.Dictionary special_stage
    {
        get => _specialStage;
        set => _specialStage = ShareCombatView(16, value);
    }
    public Godot.Collections.Dictionary melee_payload
    {
        get => _meleePayload;
        set => _meleePayload = ShareCombatView(17, value);
    }
    public Vector2 channel_target { get; set; }
    public double stream_heading { get; set; } = double.PositiveInfinity;
    private int _tool;
    private readonly List<int> _candidates = new(4);
    private readonly record struct Handling(bool WristAuto, bool Irradiation,
        bool Guided, double Channel, double Recovery, bool ChargePose, bool FixedBarrels);
    private Handling[] _handling = [];

    private Node _actor = null!;
    private static readonly StringName BindColumns = "_bind_columns", Activate = "activate_slot",
        LockTarget = "_update_lock";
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

    private void SlotNotice(int index, string name)
    {
        using var info = new Godot.Collections.Dictionary { ["slot"] = index };
        _actor.EmitSignal(Feedback, _actor, name, info);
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

    private bool MountBlocked(int index) => damage_blocked(index);

    private void TryReload(int index, Vector3I command)
    {
        if (Blocked(command)) return;
        ActivateIfHidden(index);
        if (MountBlocked(index) || !BeginReload(index)) return;
        _timesVerified = false;
        SlotNotice(index, "reloadStart");
        EnsureColumns();
    }

    // Both the authoritative roster and standalone actors enter here.
    // The presentation receives one final slot, never a partial trigger state.
    public void advance(double delta)
    {
        int visible = Step(delta);
        if (visible < 0) return;
        PublishPanel(_state);
        _state.Rig.weapon_slot = visible;
    }

    internal int Step(double delta)
    {
        var sample = Sample(delta);
        return Commit(delta, sample, Resolve(sample, delta));
    }

    private int Commit(double delta, in Inputs sample, in Orders orders, double[]? pending = null, double[]? after = null)
    {
        if (!Tick(delta, sample, orders, pending, after)) return -1;
        int visible = combo >= 0 ? combo_slot : _state.slot;
        if ((uint)secondary_charge_slot < (uint)_handling.Length && _handling[secondary_charge_slot].ChargePose)
            visible = secondary_charge_slot;
        return visible;
    }

    private bool Tick(double delta, in Inputs sample, in Orders orders, double[]? pending, double[]? after)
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
            artillery_age = artillery_age == sample.ArtilleryAge ? orders.ArtilleryAge : artillery_age + delta;
            if (artillery_age >= _handling[artillery_slot].Channel || _state.hp <= 0 || _state.stun_remaining > 0)
            {
                artillery_slot = -1;
                ClearAttackClip();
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
            TurnArtillery(delta);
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
                ClearSpecialStage();
            }
        }
        else
        {
            if (combo >= 0)
            {
                _timesVerified = false;
                if (AdvanceMelee(delta, Has(command, Work.Special), sample.Swing, orders.Strike)) command = Refresh();
            }
            if (Has(command, Work.HasJobs) && AdvanceVolley(delta, sample.DueStart, sample.DueCount, pending, after)) command = Refresh();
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
                    command = Dispatch(command, request, delta, beforeMain, beforeSub, sample, orders);
            }
        }

        primary_held = Has(command, Work.Main) && !wrist_active;
        secondary_held = Has(command, Work.Sub);
        return true;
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

    private Vector3I Dispatch(Vector3I command, Request request, double delta, double beforeMain, double beforeSub, in Inputs sample, in Orders orders)
    {
        int main = command.X, sub = command.Y;
        // A broken wrist can release the main hand on the same frame.
        if ((request & Request.Wrist) != 0 && Fire(sub, false, 0, 0, command, sample.Right, orders.Right.Carry, orders.Switching))
            command = Refresh();

        if (!wrist_active)
        {
            if ((request & Request.Charge) != 0)
            {
                if (AdvanceCharge(main, false, delta, command, sample.Left, orders.Left.Charge)) command = Refresh();
            }
            else if ((request & Request.Main) != 0)
            {
                if (combo >= 0)
                {
                    if (!primary_held && combo_slot == main) combo_buffered = true;
                }
                else if (Fire(main, false, beforeMain, delta, command, sample.Left, orders.Left.Carry, orders.Switching)) command = Refresh();
            }
        }
        if ((request & Request.ChargeSub) != 0)
        {
            if (AdvanceCharge(sub, true, delta, command, sample.Right, orders.Right.Charge)) command = Refresh();
        }
        else if ((request & Request.Offhand) != 0 && Has(command, Work.Sub) && Fire(sub, false, beforeSub, delta, command, sample.Right, orders.Right.Carry, orders.Switching))
            command = Refresh();
        return command;
    }

    private bool AdvanceCharge(int index, bool offhand, double delta, Vector3I command, in Hand prepared, double result)
    {
        bool down = Has(command, offhand ? Work.Sub : Work.Main);
        int slot = offhand ? secondary_charge_slot : charge_slot;
        double elapsed = offhand ? secondary_charge : charge;
        ref readonly Slot plan = ref _slots[index];
        var gate = GateAt(index);
        if (down && plan.Ranged && (gate & WeaponGate.Waiting) != 0) return false;
        var live = CaptureHand(index, !offhand, down, Has(command, Work.HasJobs), !plan.Ranged && Blocked(command),
            MountBlocked(index), gate, 0);
        if (live != prepared) result = ChargeInput(live, delta);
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
                SlotNotice(index, "chargeStart");
                slot = index;
                elapsed = 0;
            }
            if (elapsed < plan.Charge && result >= plan.Charge)
            {
                notified = true;
                _timesVerified = false;
                SlotNotice(index, "chargeReady");
            }
            elapsed = result;
        }
        if (offhand) { secondary_charge_slot = slot; secondary_charge = elapsed; }
        else { charge_slot = slot; charge = elapsed; }
        return notified;
    }

    public bool trigger(int index, bool charged, double previous, double delta) =>
        Fire(index, charged, previous, delta, Refresh());

    private bool Fire(int index, bool charged, double previous, double delta, Vector3I command,
        in Hand prepared = default, double proposal = -1, double switching = -1)
    {
        ActivateIfHidden(index);
        bool fired = false;
        double remainder = 0;
        for (;;)
        {
            // Ordinary held fire is usually still cooling. Avoid inspecting
            // every live volley payload for a lock until this slot is due.
            if (combo >= 0) return fired;
            var gate = GateAt(index);
            if ((gate & WeaponGate.Waiting) != 0) return fired;
            bool main = index == command.X;
            var current = CaptureHand(index, main, Has(command, main ? Work.Main : Work.Sub),
                Has(command, Work.HasJobs), Blocked(command), false, gate, previous);
            double carry = !fired && switching == switch_remaining && current == prepared
                ? proposal : TriggerRound(current, switch_remaining, delta);
            if (carry == -1) return fired;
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

    public bool step_melee(double delta, bool special) => AdvanceMelee(delta, special, default, 0);

    private bool AdvanceMelee(double delta, bool special, in SwingWindow projected, int actions)
    {
        if (combo < 0) return false;
        if (MountBlocked(combo_slot))
        {
            cancel_broken();
            return true;
        }
        _state.invulnerable = 0;
        var window = CaptureSwing(special);
        combo_age += delta;
        if (projected == default || window != projected) actions = window.Advance(delta);
        int active = combo;
        var attack = serial;
        if (DashSpeed > 0) actions &= 4; // recovery only, including on a corrected remote frame
        if (!special && HasStrike(combo_slot, combo) && _strikes[combo_slot][combo].SpinRate != 0)
        {
            if (window.Age < window.End && combo_age >= window.Start)
            {
                EmitSweep(_strikes[combo_slot][combo], window.Age);
                actions |= 1;
            }
        }
        else if ((actions & 1) != 0) _actor.EmitSignal(ShotSignal, _actor, _state.Body.Position, Vector2.FromAngle((float)_state.body_facing()), melee_payload);
        // A synchronous counter or clash overrides a chain/end in the same tick.
        if (combo != active || serial != attack) return true;
        if ((actions & 2) != 0) begin_melee(combo_slot, combo + 1, 0);
        else if ((actions & 4) != 0)
        {
            FinishStrike();
            SetCooldown(combo_slot, _handling[combo_slot].Recovery);
            combo = -1;
        }
        return actions != 0;
    }
}
