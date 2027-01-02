using System;
using Godot;

namespace ProjectWar.Battle;

public partial class WarBattleGrid
{
    internal readonly WarWeaponController.FireQueue FireQueue = new();
    public long weapon_rows_scheduled => FireQueue.Rows;
    public long weapon_requests_scheduled => FireQueue.Requests;

    // Tooling and deterministic replay use the same entry as live rosters.
    public void fire_rows(int[] indices, double delta) =>
        WarWeaponController.FireRows(this, indices, delta);
}

public partial class WarWeaponController
{
    // Only actions with immediate world side effects need a movement fence.
    // A queued shot may belong to a weapon that was switched away meanwhile.

    private bool[] _orderedSlots = [];
    private bool _hasOrderedPayload;
    public void define_order(int index, bool ordered, bool deferred)
    {
        _orderedSlots[index] = ordered;
        _hasOrderedPayload |= ordered && deferred;
    }

    private bool Ordered(int slot) => (uint)slot < (uint)_orderedSlots.Length && _orderedSlots[slot];

    internal bool RequiresOrderedTurn =>
        combo >= 0 || counter_stance || HoldingTool || _state.carrying || _state.tool_motion >= 0 ||
        _state.mount_info.Count != 0 ||
        (_state.order_fire && Ordered(_state.slot)) || (_state.order_secondary && Ordered(_state.secondary_slot)) ||
        Ordered(charge_slot) || Ordered(secondary_charge_slot) ||
        (_hasOrderedPayload && HasJobs && OrderedPending());

    // Inspect the current shot once per volley. Do not ask for the writable
    // queue merely to decide where to end the current movement batch.
    private bool OrderedPending()
    {
        for (int j = 0; j < JobCount; ++j)
        {
            if (SameGroup(j)) continue;
            if (_publicJobs == null)
            {
                ref var round = ref _rounds[j];
                if (ordered_weapon(round.View ??= round.Shot.AsGodotDictionary())) return true;
                continue;
            }
            using var row = ExposedJob(j);
            using var payload = row[Payload];
            using var shot = payload.AsGodotDictionary();
            if (ordered_weapon(shot)) return true;
        }
        return false;
    }

    [Flags]
    private enum Buttons : ushort
    {
        Main = 1, Sub = 2, HeldMain = 4, HeldSub = 8, Charging = 16, ChargingSub = 32,
        Repeat = 64, RepeatSub = 128, Charge = 256, ChargeSub = 512,
        Wrist = 1024, WristAuto = 2048, MainReady = 4096, SubReady = 8192
    }

    [Flags]
    private enum Request : byte
    {
        None = 0, Main = 1, Charge = 2, Offhand = 4, ChargeSub = 8, Wrist = 16
    }

    // The batch contains only values. No actor, Variant, dictionary or callback
    // is touched while resolving both firing channels and action clocks.
    private readonly record struct Inputs(int Main, int Sub, Buttons Bits,
        double Switching, double Channel, double Battery, Hand Left, Hand Right,
        SwingWindow Swing, double ArtilleryAge, int DueStart, int DueCount);
    private readonly record struct Orders(Request Actions, double Switching, double Channel, double Battery,
        HandEvent Left, HandEvent Right, int Strike, double ArtilleryAge);

    // Value-only commands. No payload reference (including a mutable editor
    // shot or a retained network Array) ever enters the worker's input span.
    private readonly record struct Hand(int Index, WeaponGate Gate, bool Wrist, bool Resource,
        bool CanCarry, bool Ranged, bool Stream, bool Disabled, bool Blocked, bool Charging,
        bool Down, bool InMelee, bool Broken, bool Pending, double Previous, double Cooldown,
        double Duration, double Elapsed, int ChargedSlot);
    private readonly record struct HandEvent(double Carry, double Charge);
    private readonly record struct SwingWindow(double Age, double Start, double End, double Duration, double Chain)
    {
        internal int Advance(double delta) => StrikeActions(Age, Age + delta, Start, End, Duration, Chain);
    }

    private static HandEvent SolveHand(in Hand h, double switching, double delta)
    {
        double carry = TriggerRound(h, switching, delta);
        double next = h.Duration > 0 ? ChargeInput(h, delta) : Keep;
        return new(carry, next);
    }

    private Hand CaptureHand(int index, bool main, bool down, bool pending, bool blocked, bool broken,
        WeaponGate gate, double before)
    {
        ref readonly var slot = ref _slots[index];
        return new(index, gate, slot.Wrist, index == _tool, slot.Immediate, slot.Ranged, _handling[index].Irradiation,
            _state.hp <= 0 || _state.stun_remaining > 0 || _state.guarding,
            blocked, slot.Wrist ? charge_slot >= 0 : index == _state.slot && wrist_active,
            down, combo >= 0, broken, pending, before, slot.Cooldown, slot.Charge,
            main ? charge : secondary_charge, main ? charge_slot : secondary_charge_slot);
    }
    private SwingWindow CaptureSwing(bool special)
    {
        if (special) return new(combo_age, Number(special_stage, "hitStart", 0.24),
            Number(special_stage, "hitEnd", 0.44), Number(special_stage, "animationDuration", 1.2), double.PositiveInfinity);
        if (!HasStrike(combo_slot, combo)) return new(combo_age, double.PositiveInfinity, 0, 0, double.PositiveInfinity);
        ref readonly var strike = ref _strikes[combo_slot][combo];
        return new(combo_age, strike.Start, strike.End, strike.Duration, combo_buffered ? strike.Chain : double.PositiveInfinity);
    }


    private static Request Decide(Buttons b)
    {
        Request result = Request.None;
        if ((b & Buttons.Charge) != 0)
        {
            if ((b & (Buttons.Main | Buttons.HeldMain | Buttons.Charging)) != 0)
                result |= Request.Charge;
        }
        else if ((b & Buttons.Main) != 0 && ((b & Buttons.HeldMain) == 0 ||
            (b & (Buttons.Repeat | Buttons.MainReady)) == (Buttons.Repeat | Buttons.MainReady)))
            result |= Request.Main;

        if ((b & Buttons.Wrist) != 0)
        {
            if ((b & Buttons.Sub) != 0 && ((b & Buttons.HeldSub) == 0 || (b & Buttons.WristAuto) != 0))
                result |= Request.Wrist;
        }
        else if ((b & Buttons.ChargeSub) != 0)
        {
            if ((b & (Buttons.Sub | Buttons.HeldSub | Buttons.ChargingSub)) != 0)
                result |= Request.ChargeSub;
        }
        else if ((b & Buttons.Sub) != 0 && ((b & Buttons.HeldSub) == 0 ||
            (b & (Buttons.RepeatSub | Buttons.SubReady)) == (Buttons.RepeatSub | Buttons.SubReady)))
            result |= Request.Offhand;
        return result;
    }

    private static Orders Resolve(in Inputs input, double delta)
    {
        double switching = Math.Max(0, input.Switching - delta);
        var request = Decide(input.Bits);
        var left = (request & (Request.Main | Request.Charge)) != 0
            ? SolveHand(input.Left, switching, delta) : default;
        var right = (request & (Request.Offhand | Request.ChargeSub | Request.Wrist)) != 0
            ? SolveHand(input.Right, switching, delta) : default;
        return new(request, switching, Math.Max(0, input.Channel - delta), input.Battery + delta,
            left, right, input.Swing == default ? 0 : input.Swing.Advance(delta), input.ArtilleryAge + delta);
    }

    private Buttons[] _mainMode = [], _subMode = [];

    private void CompileButtons(int index)
    {
        ref readonly var slot = ref _slots[index];
        _mainMode[index] = slot.Charge > 0 ? Buttons.Charge : slot.RepeatMain ? Buttons.Repeat : 0;
        _subMode[index] = slot.Wrist
            ? Buttons.Wrist | (_handling[index].WristAuto ? Buttons.WristAuto : 0)
            : slot.Charge > 0 ? Buttons.ChargeSub : slot.RepeatSub ? Buttons.RepeatSub : 0;
    }

    private Buttons Held()
    {
        ref readonly var row = ref Data;
        return (row.primary_held ? Buttons.HeldMain : 0) | (row.secondary_held ? Buttons.HeldSub : 0) |
            (row.charge_slot >= 0 ? Buttons.Charging : 0) |
            (row.secondary_charge_slot >= 0 ? Buttons.ChargingSub : 0);
    }

    private Buttons Channels(int main, int sub, Buttons buttons)
    {
        var mode = buttons | Held() | _mainMode[main];
        if (sub >= 0) mode |= _subMode[sub];
        else mode &= ~Buttons.Sub;
        return mode;
    }

    private Inputs Sample(double delta, int dueStart = 0, int dueCount = 0)
    {
        int main = _state.slot, sub = _state.secondary_slot;
        Buttons bits = Channels(main, sub, (_state.order_fire ? Buttons.Main : 0) | (_state.order_secondary ? Buttons.Sub : 0));
        // The prepared clock result already includes fractional rollover.
        // A correction invalidates only the corresponding trigger projection.
        if ((bits & Buttons.Repeat) != 0 && ProjectedReady(main)) bits |= Buttons.MainReady;
        if ((bits & Buttons.RepeatSub) != 0 && ProjectedReady(sub)) bits |= Buttons.SubReady;
        ref readonly var row = ref Data;
        Hand left = default, right = default;
        bool attemptLeft = (bits & Buttons.Charging) != 0 || (bits & Buttons.Main) != 0 &&
            ((bits & Buttons.HeldMain) == 0 || (bits & (Buttons.Charge | Buttons.MainReady)) != 0);
        bool attemptRight = sub >= 0 && ((bits & Buttons.ChargingSub) != 0 || (bits & Buttons.Sub) != 0 &&
            ((bits & Buttons.HeldSub) == 0 || (bits & (Buttons.WristAuto | Buttons.ChargeSub | Buttons.SubReady)) != 0));
        if (attemptLeft || attemptRight)
        {
            bool pending = HasJobs;
            bool blocked = row.aiming_artillery >= 0 || row.channel_remaining > delta ||
                special_stage.Count != 0 || _state.clash.Count != 0 ||
                (pending && Constrained(Restraint.Move | Restraint.Hammer));
            if (attemptLeft) left = CaptureHand(main, true, _state.order_fire, pending, blocked, false,
                ProjectGate(main), row.primary_held && _state.order_fire && _slots[main].Charge == 0 ? _times[main].Ready : 0);
            if (attemptRight) right = CaptureHand(sub, false, _state.order_secondary, pending, blocked, false,
                ProjectGate(sub), row.secondary_held && _state.order_secondary && _slots[sub].Charge == 0 && !_slots[sub].Wrist ? _times[sub].Ready : 0);
        }
        return new(main, sub, bits, row.switch_remaining, row.channel_remaining, row.battery_clock, left, right,
            row.combo < 0 ? default : CaptureSwing(special_stage.Count != 0), row.artillery_age, dueStart, dueCount);
    }

    private WeaponGate ProjectGate(int index) =>
        _bank != null && _bank.Projected(_indices[index], out var projected) ? projected : _gates[index];

    private bool ProjectedReady(int index) => _times[index].Ready <= 0 ||
        (_bank != null && _bank.Due(_indices[index]));

    private Request Reconcile(Vector3I command, in Inputs sample, Request requested)
    {
        // A synchronous shot/reload callback can edit even the next seat's
        // controls and magazines. Recompute the same mask only when changed.
        var bits = Channels(command.X, command.Y, (Buttons)(command.Z & (int)(Work.Main | Work.Sub)));
        if ((bits & Buttons.Repeat) != 0 && ReadyAt(command.X) <= 0) bits |= Buttons.MainReady;
        if ((bits & Buttons.RepeatSub) != 0 && ReadyAt(command.Y) <= 0) bits |= Buttons.SubReady;
        return bits == sample.Bits ? requested : Decide(bits);
    }

    internal sealed class FireQueue
    {
        private Inputs[] _inputs = [];
        private Orders[] _events = [];
        internal long Rows, Requests;
        private int _count, _due;
        private double _dt;
        private double[] _pending = [], _after = [];
        private readonly Action _resolve;
        internal FireQueue() => _resolve = ResolveRows;

        // The worker owns just these numeric buffers. Even a job transferred
        // from another host contributes only its remaining time here.
        private void ResolveRows()
        {
            int requests = 0;
            for (int k = 0; k < _count; ++k)
            {
                var orders = Resolve(_inputs[k], _dt);
                _events[k] = orders;
                if (orders.Actions != Request.None) ++requests;
            }
            for (int i = 0; i < _due; ++i) _after[i] = _pending[i] - _dt;
            Requests += requests;
            Rows += _count;
        }


        internal void Run(WarBattleGrid grid, ReadOnlySpan<int> indices, double delta)
        {
            var seats = grid.Seats;
            int count = indices.Length;
            if (count <= 0) return;
            bool probe = seats[indices[0]].probe;
            ulong start = probe ? Time.GetTicksUsec() : 0;
            if (_inputs.Length < count)
            {
                int capacity = Math.Max(count, Math.Max(32, _inputs.Length * 2));
                Array.Resize(ref _inputs, capacity);
                Array.Resize(ref _events, capacity);
            }
            _count = count;
            _dt = delta;
            _due = 0;
            for (int k = 0; k < count; ++k)
            {
                var controller = seats[indices[k]].Weapons;
                int n = controller._publicJobs == null ? controller._roundCount : 0;
                if (n > 0)
                {
                    if (_due + n > _pending.Length)
                    {
                        int size = Math.Max(32, Math.Max(_due + n, _pending.Length * 2));
                        Array.Resize(ref _pending, size);
                        Array.Resize(ref _after, size);
                    }
                    for (int j = 0; j < n; ++j) _pending[_due+j] = controller._rounds[j].Time;
                }
                _inputs[k] = controller.Sample(delta, _due, n);
                _due += n;
            }
            // A one-seat ordering fence or a preview must not incur a thread
            // rendezvous. Both call the very same detached calculation.
            if (count >= 16) grid.Worker.Run(_resolve);
            else ResolveRows();

            // Never reorder discharges, reload notifications, or shared RNG.
            // Each row becomes visible at its own event, not at collection.
            if (probe) seats[indices[0]].weapon_usec += (long)(Time.GetTicksUsec() - start);
            for (int k = 0; k < count; ++k)
            {
                var seat = seats[indices[k]];
                ulong mark = seat.probe ? Time.GetTicksUsec() : 0;
                seat.Motor?.DispatchSteps();
                seat.DispatchSurface();
                var weapons = seat.Weapons;
                int display = weapons.Commit(delta, _inputs[k], _events[k], _pending, _after);
                if (display >= 0)
                {
                    weapons.PublishPanel(seat);
                    seat.Rig.weapon_slot = display;
                }
                if (seat.probe) seat.weapon_usec += (long)(Time.GetTicksUsec() - mark);
            }
        }
    }

    internal static void FireRows(WarBattleGrid grid, ReadOnlySpan<int> indices, double delta) =>
        grid.FireQueue.Run(grid, indices, delta);
}
