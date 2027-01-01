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
    private static readonly StringName OrderedPayload = "_ordered_weapon";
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
                if (_scene.Call(OrderedPayload, _rounds[j].Shot).AsBool()) return true;
                continue;
            }
            using var row = ExposedJob(j);
            using var payload = row[Payload];
            if (_scene.Call(OrderedPayload, payload).AsBool()) return true;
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
        double Switching, double Channel, double Battery);
    private readonly record struct Orders(Request Actions, double Switching, double Channel, double Battery);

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

    private static Orders Resolve(in Inputs input, double delta) => new(
        Decide(input.Bits), Math.Max(0, input.Switching - delta),
        Math.Max(0, input.Channel - delta), input.Battery + delta);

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

    private Inputs Sample()
    {
        int main = _state.slot, sub = _state.secondary_slot;
        Buttons bits = Channels(main, sub, (_state.order_fire ? Buttons.Main : 0) | (_state.order_secondary ? Buttons.Sub : 0));
        // The prepared clock result already includes fractional rollover.
        // A correction invalidates only the corresponding trigger projection.
        if ((bits & Buttons.Repeat) != 0 && ProjectedReady(main)) bits |= Buttons.MainReady;
        if ((bits & Buttons.RepeatSub) != 0 && ProjectedReady(sub)) bits |= Buttons.SubReady;
        ref readonly var row = ref Data;
        return new(main, sub, bits, row.switch_remaining, row.channel_remaining, row.battery_clock);
    }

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

        internal void Run(WarUnitState[] seats, ReadOnlySpan<int> indices, double delta)
        {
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
            for (int k = 0; k < count; ++k)
                _inputs[k] = seats[indices[k]].Weapons.Sample();

            int requests = 0;
            for (int k = 0; k < count; ++k)
            {
                var orders = Resolve(_inputs[k], delta);
                _events[k] = orders;
                if (orders.Actions != Request.None) ++requests;
            }
            Requests += requests;
            Rows += count;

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
                int display = weapons.Commit(delta, _inputs[k], _events[k]);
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
        grid.FireQueue.Run(grid.Seats, indices, delta);
}
