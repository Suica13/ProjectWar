using System;

namespace ProjectWar.Battle;

// Each active slot has one dense row in the battle's numeric work list.
// No node or native Godot container is touched by the integration pass.
// Results are provisional: the turn of an earlier actor can still disarm,
// transform, stun or resupply a later actor before its clocks are due.
internal readonly record struct WeaponTimes(double Ready, double Reload, double Heat, bool Locked)
{
    internal bool Warm => Heat != 0 || Locked;
    internal bool Running(bool thermal) => Ready > 0 || Reload > 0 || (thermal && Warm);
}

// A loaded cartridge and a round available through the energy reserve are
// different from an empty, reloadable magazine. Compile those decisions beside
// the clock result, before considering live input, hand damage or action locks.
[Flags]
internal enum WeaponGate : byte
{
    Waiting = 1, Fed = 2, Empty = 4, Reload = 8, AutoReload = 16
}

internal readonly record struct WeaponFeed(int Rounds, int Reserve, int Capacity, bool Direct)
{
    internal WeaponGate Evaluate(WeaponTimes time)
    {
        WeaponGate flags = time.Ready > 0 || time.Reload > 0 || time.Locked ? WeaponGate.Waiting : 0;
        if (Rounds > 0 || (Direct && Reserve > 0)) flags |= WeaponGate.Fed;
        else if (Capacity > 0) flags |= WeaponGate.Empty;
        if (!Direct && Capacity > 0 && Rounds < Capacity && Reserve > 0 && time.Reload <= 0)
        {
            flags |= WeaponGate.Reload;
            if (Rounds <= 0) flags |= WeaponGate.AutoReload;
        }
        return flags;
    }

    internal WeaponFeed Fill()
    {
        int transfer = Math.Min(Capacity - Rounds, Reserve);
        return this with { Rounds = Rounds + transfer, Reserve = Reserve - transfer };
    }
}

internal readonly record struct WeaponResult(WeaponTimes Time, WeaponFeed Feed, WeaponGate Gate)
{
    internal static WeaponResult Resolve(WeaponTimes time, WeaponFeed feed) =>
        new(time, feed, feed.Evaluate(time));
}

internal readonly record struct WeaponWork(WeaponTimes Source, WeaponFeed Feed, bool Thermal, double Recovery)
{
    internal WeaponResult Integrate(double dt)
    {
        var (ready, reload, heat, locked) = Source;
        if (ready > 0) ready = ready <= dt + 0.0000001 ? 0 : ready - dt;
        if (reload > 0) reload = Math.Max(0, reload - dt);
        if (Thermal && (heat != 0 || locked))
        {
            heat = Math.Max(0, heat - Recovery * dt);
            if (heat == 0) locked = false;
        }
        // The transfer is speculative too. Only the owning actor's turn
        // may publish the new counts and notify reload listeners.
        var stock = Source.Reload > 0 && reload == 0 ? Feed.Fill() : Feed;
        return WeaponResult.Resolve(new(ready, reload, heat, locked), stock);
    }
}

internal sealed class WeaponClockBank
{
    // Keep ownership out of the arithmetic loop. Swap removal only changes
    // one reverse address. Slot order at commit is always the equipped order.
    private readonly record struct Address(int[] Map, int Slot);
    private WeaponWork[] _input = [];
    private WeaponResult[] _output = [];
    private Address[] _owner = [];
    private bool[] _valid = [];
    private int _count;
    private double _delta;
    private bool _open;
    internal long Prepared, Applied;

    private BattleWork? _worker;
    private bool _computed;
    internal double[] WorkStats() => _worker?.Statistics() ?? [0, 0, 0, 0];

    // The decision pass still sees the old clocks. Only integration is
    // brought forward. A change of kit, ammo or ownership cancels the result
    // before editing a row. Never open the bank to consumers in this phase.
    internal void ComputeDuringDecisions(double delta)
    {
        if (_open || _count < 48 || !BattleWork.Available) return;
        _delta = delta;
        (_worker ??= new BattleWork(Integrate)).Start();
        _computed = true;
    }

    internal void Join() => _worker?.Finish();

    private void Invalidate()
    {
        if (!_computed) return;
        _computed = false;
        Join();
    }

    private void Integrate()
    {
        for (int i = 0; i < _count; ++i)
            _output[i] = _input[i].Integrate(_delta);
    }

    internal void Prepare(double delta)
    {
        if (_computed) Join();
        if (!_computed || _delta != delta)
        {
            _delta = delta;
            Integrate();
        }
        _computed = false;
        _open = true;
        Array.Fill(_valid, true, 0, _count);
        Prepared += _count;
    }

    internal void End()
    {
        Invalidate();
        _open = false;
    }

    internal bool Projected(int row, out WeaponGate gate)
    {
        bool valid = row >= 0 && _open && _valid[row];
        gate = valid ? _output[row].Gate : default;
        return valid;
    }

    internal bool Due(int row) => row >= 0 && _open && _valid[row] && _output[row].Time.Ready <= 0;

    internal void Put(int[] map, int slot, WeaponWork work)
    {
        Invalidate();
        int row = map[slot];
        if (row < 0)
        {
            if (_count == _input.Length)
            {
                int capacity = Math.Max(32, _count * 2);
                Array.Resize(ref _input, capacity);
                Array.Resize(ref _output, capacity);
                Array.Resize(ref _owner, capacity);
                Array.Resize(ref _valid, capacity);
            }
            row = map[slot] = _count++;
            _owner[row] = new(map, slot);
        }
        _input[row] = work;
        _valid[row] = false;
    }

    internal void Remove(int[] map, int slot)
    {
        int row = map[slot];
        if (row < 0) return;
        Invalidate();
        map[slot] = -1;
        int last = --_count;
        if (row != last)
        {
            var moved = _owner[last];
            _owner[row] = moved;
            moved.Map[moved.Slot] = row;
            _input[row] = _input[last];
            _output[row] = _output[last];
            _valid[row] = _valid[last];
        }
        _owner[last] = default;
    }

    internal WeaponResult Consume(int row, double delta)
    {
        if (!_open || !_valid[row] || _delta != delta)
            return _input[row].Integrate(delta);
        _valid[row] = false;
        ++Applied;
        return _output[row];
    }
}
