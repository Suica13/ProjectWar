using System;
using Godot;
using GArray = Godot.Collections.Array;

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

    internal void Prepare(double delta)
    {
        _delta = delta;
        _open = true;
        int count = _count;
        for (int i = 0; i < count; ++i)
            _output[i] = _input[i].Integrate(delta);
        Array.Fill(_valid, true, 0, count);
        Prepared += count;
    }

    internal void End() => _open = false;

    internal bool Due(int row) => row >= 0 && _open && _valid[row] && _output[row].Time.Ready <= 0;

    internal void Put(int[] map, int slot, WeaponWork work)
    {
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

public partial class WarBattleGrid
{
    private readonly WeaponClockBank _weaponBank = new();
    private WarUnitState[]? _weaponRoster;
    public long weapon_slots_prepared => _weaponBank.Prepared;
    public long weapon_slots_applied => _weaponBank.Applied;

    public void PrepareWeapons(double delta)
    {
        if (Isolated) return;
        if (!ReferenceEquals(_weaponRoster, Seats))
        {
            _weaponRoster = Seats;
            foreach (var seat in Seats) seat.Weapons?.UseBank(_weaponBank);
        }
        _weaponBank.Prepare(delta);
    }

    public void EndWeapons() => _weaponBank.End();
}

public partial class WarWeaponController
{
    private WeaponClockBank? _bank;
    private WeaponTimes[] _times = [];
    private WeaponFeed[] _stock = [];
    private WeaponGate[] _gates = [];
    private int _autoReloadCount;
    [Flags]
    private enum Column { Ready = 1, Reload = 2, Heat = 4, Locked = 8, Ammo = 16, Reserve = 32 }
    private Column _exposed, _stale;
    public int exposed_columns => (int)_exposed;
    private bool[] _equipped = [];
    private int[] _indices = [];
    // Bit positions refer to equipped order, not raw slot ID. This matters
    // for asymmetric kits whose offhand slots precede the main weapon IDs.
    private ulong[] _address = [];
    private ulong _active;
    private int _hotCount, _warmCount, _readyCount;
    private readonly GArray _visibleTimes = new(), _publishedTimes = new();
    private GArray _shownReady = null!, _shownReload = null!, _shownHeat = null!, _shownLocked = null!,
        _shownAmmo = null!, _shownReserve = null!;

    private void DropRows()
    {
        if (_bank == null) return;
        foreach (int i in _enabled) _bank.Remove(_indices, i);
    }

    internal void UseBank(WeaponClockBank? bank)
    {
        if (ReferenceEquals(_bank, bank)) return;
        DropRows();
        _bank = bank;
        if (bank == null) return;
        foreach (int i in _enabled)
            if (_times[i].Running(_slots[i].Thermal)) bank.Put(_indices, i, WorkFor(i));
    }

    private void ResetClocks(int count)
    {
        DropRows();
        _exposed = _stale = 0;
        _visibleTimes.Clear();
        _publishedTimes.Clear();
        _shownReady = _shownReload = _shownHeat = _shownLocked = _shownAmmo = _shownReserve = null!;
        _times = new WeaponTimes[count];
        _stock = new WeaponFeed[count];
        _gates = new WeaponGate[count];
        _autoReloadCount = 0;
        _indices = new int[count];
        _address = new ulong[count];
        _active = 0;
        _equipped = new bool[count];
        Array.Fill(_indices, -1);
        _hotCount = _warmCount = _readyCount = 0;
    }

    public void seal_loadout(int[] enabled)
    {
        for (int i = 0; i < _slots.Length; ++i)
        {
            _stock[i] = new(_ammo[i].AsInt32(), _reserve[i].AsInt32(), _slots[i].Capacity, _slots[i].ReserveFeed);
            _gates[i] = _stock[i].Evaluate(_times[i]);
        }
        clock_plan(enabled);
    }

    public void clock_plan(int[] enabled)
    {
        DropRows();
        Array.Clear(_equipped);
        _enabled = enabled;
        _hotCount = 0;
        _autoReloadCount = 0;
        _active = 0;
        for (int k = 0; k < enabled.Length; ++k)
        {
            int i = enabled[k];
            _equipped[i] = true;
            _address[i] = k < 64 ? 1UL << k : 0;
            ref readonly Slot slot = ref _slots[i];
            if ((_gates[i] & WeaponGate.AutoReload) != 0)
            {
                ++_autoReloadCount;
                _active |= _address[i];
            }
            if (!_times[i].Running(slot.Thermal)) continue;
            ++_hotCount;
            _active |= _address[i];
            _bank?.Put(_indices, i, WorkFor(i));
        }
    }

    private WeaponWork WorkFor(int i)
    {
        ref readonly Slot slot = ref _slots[i];
        return new(_times[i], _stock[i], slot.Thermal, _times[i].Locked ? slot.HotRecovery : slot.Recovery);
    }

    // A new loadout starts with all six columns private. The first getter
    // materializes that column once. Keep the array live until loadout reset,
    // including edits through aliases retained by prediction and HUD code.
    public void observe_column(int bit)
    {
        var column = (Column)bit;
        if ((_exposed & column) != 0) return;
        Flush(column);
        switch (column)
        {
            case Column.Ready: _shownReady = _ready.Duplicate(); break;
            case Column.Reload: _shownReload = _reload.Duplicate(); break;
            case Column.Heat: _shownHeat = _heat.Duplicate(); break;
            case Column.Locked: _shownLocked = _locked.Duplicate(); break;
            case Column.Ammo: _shownAmmo = _ammo.Duplicate(); break;
            case Column.Reserve: _shownReserve = _reserve.Duplicate(); break;
            default: throw new ArgumentOutOfRangeException(nameof(bit));
        }
        _exposed |= column;
        BindViews();
    }

    // Snapshots make copies, never aliases. Flush the touched private
    // columns only, so replication doesn't turn every AI into a permanent
    // six-array editor watch. A later alias still receives up-to-date data.
    public void prepare_snapshot() => Flush(_stale);

    private void Flush(Column request)
    {
        var dirty = request & _stale;
        if (dirty == 0) return;
        if ((dirty & Column.Ready) != 0)
            for (int i = 0; i < _times.Length; ++i) _ready[i] = _times[i].Ready;
        if ((dirty & Column.Reload) != 0)
            for (int i = 0; i < _times.Length; ++i) _reload[i] = _times[i].Reload;
        if ((dirty & Column.Heat) != 0)
            for (int i = 0; i < _times.Length; ++i) _heat[i] = _times[i].Heat;
        if ((dirty & Column.Locked) != 0)
            for (int i = 0; i < _times.Length; ++i) _locked[i] = _times[i].Locked;
        if ((dirty & Column.Ammo) != 0)
            for (int i = 0; i < _stock.Length; ++i) _ammo[i] = _stock[i].Rounds;
        if ((dirty & Column.Reserve) != 0)
            for (int i = 0; i < _stock.Length; ++i) _reserve[i] = _stock[i].Reserve;
        _stale &= ~dirty;
    }

    private void BindViews()
    {
        if (_exposed == 0) return;
        _visibleTimes.Clear();
        _publishedTimes.Clear();
        Add(Column.Ready, _ready, _shownReady);
        Add(Column.Reload, _reload, _shownReload);
        Add(Column.Heat, _heat, _shownHeat);
        Add(Column.Locked, _locked, _shownLocked);
        Add(Column.Ammo, _ammo, _shownAmmo);
        Add(Column.Reserve, _reserve, _shownReserve);

        void Add(Column column, GArray current, GArray shown)
        {
            if ((_exposed & column) == 0) return;
            _visibleTimes.Add(current);
            _publishedTimes.Add(shown);
        }
    }

    private void ReadClockEdits()
    {
        if (_exposed == 0) return;
        if (_exposed == Column.Ammo ? _ammo.RecursiveEqual(_shownAmmo) :
            _visibleTimes.RecursiveEqual(_publishedTimes)) return;
        bool ready = (_exposed & Column.Ready) != 0 && !_ready.RecursiveEqual(_shownReady);
        bool reload = (_exposed & Column.Reload) != 0 && !_reload.RecursiveEqual(_shownReload);
        bool heat = (_exposed & Column.Heat) != 0 && !_heat.RecursiveEqual(_shownHeat);
        bool locked = (_exposed & Column.Locked) != 0 && !_locked.RecursiveEqual(_shownLocked);
        bool ammo = (_exposed & Column.Ammo) != 0 && !_ammo.RecursiveEqual(_shownAmmo);
        bool reserve = (_exposed & Column.Reserve) != 0 && !_reserve.RecursiveEqual(_shownReserve);
        for (int i = 0; i < _times.Length; ++i)
        {
            var old = _times[i];
            WeaponTimes actual = new(ready ? _ready[i].AsDouble() : old.Ready,
                reload ? _reload[i].AsDouble() : old.Reload,
                heat ? _heat[i].AsDouble() : old.Heat,
                locked ? _locked[i].AsBool() : old.Locked);
            var feed = _stock[i];
            if (ammo) feed = feed with { Rounds = _ammo[i].AsInt32() };
            if (reserve) feed = feed with { Reserve = _reserve[i].AsInt32() };
            if (actual != old || feed != _stock[i]) Store(i, WeaponResult.Resolve(actual, feed), true);
        }
    }

    private void StoreClock(int i, WeaponTimes next, bool fromLive = false) =>
        Store(i, WeaponResult.Resolve(next, _stock[i]), fromLive);

    private void Store(int i, in WeaponResult result, bool fromLive = false)
    {
        var next = result.Time;
        var old = _times[i];
        if (result.Feed.Rounds != _stock[i].Rounds)
        {
            if ((_exposed & Column.Ammo) == 0) _stale |= Column.Ammo;
            else
            {
                if (!fromLive) _ammo[i] = result.Feed.Rounds;
                _shownAmmo[i] = result.Feed.Rounds;
            }
        }
        if (result.Feed.Reserve != _stock[i].Reserve)
        {
            if ((_exposed & Column.Reserve) == 0) _stale |= Column.Reserve;
            else
            {
                if (!fromLive) _reserve[i] = result.Feed.Reserve;
                _shownReserve[i] = result.Feed.Reserve;
            }
        }
        _stock[i] = result.Feed;
        var changed = result.Gate ^ _gates[i];
        _gates[i] = result.Gate;
        if (old.Ready != next.Ready)
        {
            if ((_exposed & Column.Ready) == 0) _stale |= Column.Ready;
            else
            {
                if (!fromLive) _ready[i] = next.Ready;
                _shownReady[i] = next.Ready;
            }
            if ((old.Ready != 0) != (next.Ready != 0)) _readyCount += next.Ready != 0 ? 1 : -1;
        }
        if (old.Reload != next.Reload)
        {
            if ((_exposed & Column.Reload) == 0) _stale |= Column.Reload;
            else
            {
                if (!fromLive) _reload[i] = next.Reload;
                _shownReload[i] = next.Reload;
            }
        }
        if (old.Heat != next.Heat)
        {
            if ((_exposed & Column.Heat) == 0) _stale |= Column.Heat;
            else
            {
                if (!fromLive) _heat[i] = next.Heat;
                _shownHeat[i] = next.Heat;
            }
        }
        if (old.Locked != next.Locked)
        {
            if ((_exposed & Column.Locked) == 0) _stale |= Column.Locked;
            else
            {
                if (!fromLive) _locked[i] = next.Locked;
                _shownLocked[i] = next.Locked;
            }
        }
        if (old.Warm != next.Warm) _warmCount += next.Warm ? 1 : -1;
        _times[i] = next;
        if (!_equipped[i]) return;
        if ((changed & WeaponGate.AutoReload) != 0)
            _autoReloadCount += (result.Gate & WeaponGate.AutoReload) != 0 ? 1 : -1;
        bool thermal = _slots[i].Thermal;
        bool running = next.Running(thermal);
        if (running || (result.Gate & WeaponGate.AutoReload) != 0) _active |= _address[i];
        else _active &= ~_address[i];
        if (running != old.Running(thermal)) _hotCount += running ? 1 : -1;
        if (running) _bank?.Put(_indices, i, WorkFor(i));
        else _bank?.Remove(_indices, i);
    }

    private void SetCooldown(int i, double seconds)
    {
        EnsureColumns();
        StoreClock(i, _times[i] with { Ready = seconds });
    }

    public void tick_clocks(double delta)
    {
        EnsureColumns();
        AdvanceClocks(delta, new(-1, -1, 0), out _, out _);
    }

    private bool AdvanceClocks(double delta, Vector3I command, out double beforeMain, out double beforeSub)
    {
        _candidates.Clear();
        EnsureColumns();
        ReadClockEdits();
        beforeMain = primary_held && Has(command, Work.Main) ? _times[command.X].Ready : 0;
        beforeSub = command.Y >= 0 && secondary_held && Has(command, Work.Sub) ? _times[command.Y].Ready : 0;
        bool ammo = _autoReloadCount > 0;
        if (_hotCount == 0 && !ammo) return false;

        // If a reload listener writes a later slot the original pass still
        // decides which categories of clocks advance. Call the listener
        // before cooling the completed slot, as on a standalone unit.
        bool anyReady = _readyCount > 0, anyHeat = _warmCount > 0;
        bool notified = false;
        var loadout = _slots;
        var equipped = _enabled;
        for (int cursor = 0; cursor < equipped.Length; ++cursor)
        {
            // Re-read the mask after each event. Reload handlers may arm
            // any later slot before it becomes due. Very large custom kits
            // and changed plans simply walk their remaining authored order.
            if (equipped.Length <= 64 && ReferenceEquals(equipped, _enabled))
            {
                ulong pending = _active >> cursor;
                if (pending == 0) break;
                cursor += System.Numerics.BitOperations.TrailingZeroCount(pending);
            }
            int i = equipped[cursor];
            WeaponTimes current = _times[i];
            if (current.Running(_slots[i].Thermal))
            {
                var result = _bank != null ? _bank.Consume(_indices[i], delta) : WorkFor(i).Integrate(delta);
                WeaponTimes next = result.Time;
                if (notified)
                {
                    if (!anyReady) next = next with { Ready = current.Ready };
                    if (!anyHeat) next = next with { Heat = current.Heat, Locked = current.Locked };
                    result = WeaponResult.Resolve(next, result.Feed);
                }
                if (current.Reload > 0 && next.Reload == 0)
                {
                    Store(i, WeaponResult.Resolve(next with { Heat = current.Heat, Locked = current.Locked }, result.Feed));
                    _empty[i] = false;
                    notified = true;
                    _scene.Call(ReloadFinished, i);
                    EnsureColumns();
                    if (!ReferenceEquals(loadout, _slots)) return true;
                    ReadClockEdits();
                    if (anyHeat && _slots[i].Thermal && _times[i].Warm)
                    {
                        var cooled = WorkFor(i).Integrate(delta).Time;
                        StoreClock(i, _times[i] with { Heat = cooled.Heat, Locked = cooled.Locked });
                    }
                }
                else if (current != next) Store(i, result);
            }
            if (ammo && (_gates[i] & WeaponGate.AutoReload) != 0) queue_reload(i);
        }
        return notified;
    }
}
