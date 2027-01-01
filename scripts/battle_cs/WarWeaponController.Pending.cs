using System;
using Godot;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// The pending sequence is numeric until a caller actually requests writable
// dictionaries. The same commit loop also accepts those dictionaries, including
// a transferred host's arbitrary remaining times and presentation-only jobs.
public partial class WarWeaponController
{
    private const int PendingDisplay = 15;
    private static readonly Variant LocksAction = "locksActions", ShotId = "id";
    [Flags]
    private enum Restraint : byte { None = 0, Move = 1, Hammer = 2, Wrist = 4, CheckLive = 8 }

    private struct DeferredRound
    {
        public Variant Shot;
        // A burst can be edited during its first discharge. Retain a view of
        // the live payload, never a copy of its flags, until this row retires.
        public GDictionary? View;
        public void Release()
        {
            View?.Dispose();
            Shot.Dispose();
        }
        public double Time, Age;
        public int Slot, Station, Number;
        public long Group;
        public Restraint Conditions;
        public bool? Independent;

        public readonly void Write(GDictionary row)
        {
            row[Remaining] = Time;
            row[SlotKey] = Slot;
            row[Payload] = Shot;
            if (Station >= 0) row[WarWeaponController.Station] = Station;
            if (Number >= 0) row[RoundIndex] = Number;
            if (Age >= 0) row[ChargeAge] = Age;
        }
    }

    private DeferredRound[] _rounds = [];
    private int _roundCount;
    private long _nextGroup;
    private GArray? _publicJobs;
    private GDictionary? _preview;
    private int JobCount => _publicJobs?.Count ?? _roundCount;
    public bool published_jobs => _publicJobs != null;

    // The Array can be retained and mutated by GDScript after a getter, even
    // inside a fire signal. Never detach a public queue on a tick or reset.
    public GArray jobs
    {
        get
        {
            if (_publicJobs != null) return _publicJobs;
            var exposed = new GArray();
            for (int j = 0; j < _roundCount; ++j)
            {
                using var job = RentRound();
                _rounds[j].Write(job);
                exposed.Add(job);
            }
            jobs = exposed;
            return exposed;
        }
        set
        {
            ReleasePrivate();
            _publicJobs = value;
            presentation[PendingDisplay] = value;
        }
    }

    private void ReleasePrivate()
    {
        for (int j = 0; j < _roundCount; ++j) _rounds[j].Release();
        Array.Clear(_rounds, 0, _roundCount);
        _roundCount = 0;
        _preview?.Clear();
    }

    public void clear_pending()
    {
        if (_publicJobs != null) _publicJobs.Clear();
        else if (_roundCount > 0)
        {
            ReleasePrivate();
            presentation[PendingDisplay] = false;
        }
    }

    // Reusable read view solely for the wind-up effect. A zero-delay round
    // without stored charge has no gathering phase to draw.
    public GDictionary first_pending()
    {
        _preview ??= new();
        _preview.Clear();
        if (_roundCount > 0 && (_rounds[0].Time > 0 || _rounds[0].Age > 0))
            _rounds[0].Write(_preview);
        return _preview;
    }

    private static Restraint Inspect(GDictionary payload, Restraint mask = Restraint.Move | Restraint.Hammer | Restraint.Wrist)
    {
        Restraint result = Restraint.None;
        if ((mask & Restraint.Move) != 0 && payload.TryGetValue(LocksAction, out var blocks) && blocks.AsBool()) result |= Restraint.Move;
        if ((mask & Restraint.Wrist) != 0 && payload.TryGetValue(SymmetricWrist, out var wrist) && wrist.AsBool()) result |= Restraint.Wrist;
        if ((mask & Restraint.Hammer) != 0 && payload.TryGetValue(ShotId, out var id))
        {
            using (id)
                if (id.AsString() == "EF_SHM") result |= Restraint.Hammer;
        }
        return result;
    }

    private GDictionary ExposedJob(int j)
    {
        using var entry = _publicJobs![j];
        return entry.AsGodotDictionary();
    }

    // All rounds of one unreplaced burst share a payload. Inspect a
    // mutable payload once per query, never cache across a signal.
    private Restraint Constraints(int j, Restraint test)
    {
        if (_publicJobs == null)
        {
            ref var round = ref _rounds[j];
            if (round.Conditions != Restraint.CheckLive) return round.Conditions;
            return Inspect(round.View ??= round.Shot.AsGodotDictionary(), test);
        }
        using var row = ExposedJob(j);
        using var entry = row.TryGetValue(Payload, out var value) ? value : default(Variant);
        if (entry.VariantType != Variant.Type.Dictionary) return Restraint.None;
        using var shot = entry.AsGodotDictionary();
        return Inspect(shot, test);
    }

    private bool SameGroup(int j) => _publicJobs == null && j > 0 && _rounds[j].Group == _rounds[j-1].Group;

    private bool Constrained(Restraint test)
    {
        int count = JobCount;
        for (int j = 0; j < count; ++j)
            if (!SameGroup(j) && (Constraints(j, test) & test) != 0) return true;
        return false;
    }

    // Public effect packets copy only the blocking bit. Reading them must
    // not permanently convert a private queue into network-editable jobs.
    public byte[] snapshot_locks()
    {
        var result = new byte[JobCount];
        for (int j = 0; j < result.Length; ++j)
            result[j] = SameGroup(j) ? result[j-1] : (byte)(Constraints(j, Restraint.Move) & Restraint.Move);
        return result;
    }

    public bool wrist_busy() => Constrained(Restraint.Wrist);

    public void cancel_broken_rounds()
    {
        for (int j = JobCount - 1; j >= 0; --j)
        {
            int slot;
            if (_publicJobs == null) slot = _rounds[j].Slot;
            else
            {
                using var row = ExposedJob(j);
                if (!row.TryGetValue(SlotKey, out var value)) continue;
                slot = value.AsInt32();
            }
            if (damage_blocked(slot)) CancelRound(j);
        }
    }

    public void cancel_wrist_rounds()
    {
        for (int j = JobCount - 1; j >= 0; --j)
            if ((Constraints(j, Restraint.Wrist) & Restraint.Wrist) != 0) CancelRound(j);
    }

    private void CancelRound(int index)
    {
        if (_publicJobs == null) RemovePrivate(index);
        else _publicJobs.RemoveAt(index);
    }

    private void Enqueue(DeferredRound round)
    {
        if (_publicJobs != null)
        {
            using var job = RentRound();
            round.Write(job);
            _publicJobs.Add(job);
            round.Shot.Dispose();
            return;
        }
        if (_roundCount == _rounds.Length) Array.Resize(ref _rounds, Math.Max(2, _roundCount * 2));
        _rounds[_roundCount++] = round;
        if (_roundCount == 1) presentation[PendingDisplay] = true;
    }

    private void RemovePrivate(int j)
    {
        _rounds[j].Release();
        int tail = --_roundCount;
        if (j < tail) Array.Copy(_rounds, j + 1, _rounds, j, tail - j);
        _rounds[tail] = default;
        if (j == 0) _preview?.Clear();
        if (tail == 0) presentation[PendingDisplay] = false;
    }

    public void retain_main_rounds(int main)
    {
        // The script adapter handles filter() on an exposed array so callers
        // retaining the old reference see exactly the pre-switch contents.
        for (int j = _roundCount - 1; j >= 0; --j)
            if (_rounds[j].Slot != main && _rounds[j].Station < 0) RemovePrivate(j);
    }

    // The mode of a queue may change in mid-event. In particular, a listener
    // can obtain the entire pending Array for the first time during discharge.
    private bool AdvanceVolley(double delta, int start, int prepared, double[]? before, double[]? after)
    {
        bool emitted = false;
        for (int j = JobCount - 1; j >= 0; --j)
        {
            if (j >= JobCount) continue; // Cleared by an earlier re-entrant callback.
            using var row = _publicJobs == null ? null : ExposedJob(j);
            DeferredRound round;
            if (row == null)
            {
                double current = _rounds[j].Time;
                _rounds[j].Time = j < prepared && current == before![start+j] ? after![start+j] : current - delta;
                if (_rounds[j].Time > 0) continue;
                round = _rounds[j];
            }
            else
            {
                if (!row.TryGetValue(Remaining, out var remaining)) continue;
                double time = remaining.AsDouble() - delta;
                row[Remaining] = time;
                if (time > 0) continue;
                round = new DeferredRound
                {
                    Slot = row.TryGetValue(SlotKey, out var slot) ? slot.AsInt32() : -1,
                    Station = row.TryGetValue(Station, out var station) ? station.AsInt32() : -1,
                    Number = row.TryGetValue(RoundIndex, out var number) ? number.AsInt32() : 0,
                    Shot = row.TryGetValue(Payload, out var payload) ? payload : default
                };
            }
            emitted = true;
            using var borrowed = row != null ? round.Shot : default(Variant);
            if (round.Shot.VariantType == Variant.Type.Dictionary)
            {
                using var shot = round.Shot.AsGodotDictionary();
                Emit(round.Slot, shot, round.Station, Math.Max(0, round.Number), false, round.Independent);
            }
            _timesVerified = false;
            if (j >= JobCount) continue;
            if (_publicJobs == null) RemovePrivate(j);
            else
            {
                using var late = row == null ? ExposedJob(j) : null;
                var job = row ?? late!;
                _publicJobs.RemoveAt(j);
                job.Clear();
                _freeRounds.Add(job);
            }
        }
        return emitted;
    }

    // A final linked round can exhaust the magazine while its payload still
    // holds the action lock. Retry after that job has been removed.
    public void finish_discharge(int index)
    {
        if ((uint)index >= (uint)_slots.Length) return;
        ref readonly var spec = ref _slots[index];
        if (spec.Capacity <= 0 || spec.ReserveFeed || rounds_left(index) != 0) return;
        reload_weapon(index);
        if ((uint)index < (uint)_slots.Length && reload_time(index) <= 0 && in_stock(index)) queue_reload(index);
    }
}
