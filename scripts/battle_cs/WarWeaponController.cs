using System;
using Godot;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

/// <summary>
/// One controller per combatant. Slot definitions are fixed until the next
/// loadout. Private columns remain managed. HUD, AI and network callers
/// transparently publish only the mutable arrays they actually request.
/// </summary>
public partial class WarWeaponController : RefCounted
{
    private readonly record struct Slot(int Capacity, int Limit, bool ReserveFeed,
        bool Thermal, double Reload, bool Ranged,
        double Charge, double Cooldown, bool RepeatMain, bool RepeatSub, bool Wrist,
        bool Immediate, double Recovery, double HotRecovery);

    private static readonly StringName StrikeVector = "_strike_vector";
    private Node _scene = null!;
    private Slot[] _slots = [];
    private GArray _ammo = null!, _reserve = null!, _ready = null!, _reload = null!,
        _heat = null!, _locked = null!, _empty = null!;

    public void reset_loadout(Node scene, int count, WarUnitState state, int resource)
    {
        _scene = scene;
        _state = state;
        _actor = (Node)scene.Get("actor").AsGodotObject();
        _timesVerified = false;
        ResetClocks(count);
        _tool = resource;
        ResetInputs(count);
        _enabled = [];
        _slots = new Slot[count];
        _strikes = new Strike[count][];
    }

    public void define_slot(int index, int capacity, int limit, bool reserveFeed,
        bool thermal, double reload, bool ranged,
        double charge, double cooldown, bool repeatMain, bool repeatSub, bool wrist,
        bool immediate, double recovery, double hotRecovery)
    {
        _slots[index] = new Slot(capacity, limit, reserveFeed, thermal,
            reload, ranged, charge, cooldown, repeatMain, repeatSub, wrist, immediate, recovery, hotRecovery);
    }

    // These wrappers own references, not the contents. Rebinding a column
    // must not invalidate aliases held by the editor or replication code.
    private void ReleaseColumns()
    {
        _ammo?.Dispose(); _reserve?.Dispose(); _ready?.Dispose(); _reload?.Dispose();
        _heat?.Dispose(); _locked?.Dispose(); _empty?.Dispose();
    }

    private void ReleaseTriggers()
    {
        _activeSources?.Dispose(); _plans?.Dispose(); _barrels?.Dispose(); _freeRounds?.Dispose();
    }

    public void release_views()
    {
        ReleaseColumns();
        ReleaseTriggers();
        ReleaseShown();
        _targets?.Dispose(); _progress?.Dispose();
        _visibleTimes.Dispose(); _publishedTimes.Dispose();
        _publicJobs?.Dispose();
        presentation.Dispose();
    }

    public void bind_columns(GArray ammo, GArray reserve, GArray ready,
        GArray reload, GArray heat, GArray locked, GArray empty)
    {
        ReleaseColumns();
        _ammo = ammo;
        _reserve = reserve;
        _ready = ready;
        _reload = reload;
        _heat = heat;
        _locked = locked;
        _empty = empty;
        BindViews();
        _timesVerified = false;
        _columnsDirty = false;
    }

    private int[] _enabled = [];
    private long _steps;
    public long steps() => _steps;

    [Flags]
    private enum Work
    {
        Main = 1, Sub = 2, Clash = 4, Carry = 8, Special = 16, HasJobs = 32
    }

    private bool _columnsDirty;
    public void invalidate_columns()
    {
        _timesVerified = false;
        _columnsDirty = true;
    }
    private void EnsureColumns()
    {
        if (_columnsDirty) _scene.Call(BindColumns);
    }

    // A managed step validates its live columns once. Between the clock
    // pass and a scene callback we can read them without crossing the engine
    // boundary. Unrelated script calls and late panel refreshes stay live.
    private bool _timesVerified;
    private double ReadyAt(int i) => _timesVerified || (_exposed & Column.Ready) == 0
        ? _times[i].Ready : _ready[i].AsDouble();
    // AI and pose sampling consume values, never mutable Array references.
    // Reading a retained script column directly preserves corrections made
    // since the last tick without publishing every other weapon column.
    private int RoundsAt(int i) => (_exposed & Column.Ammo) == 0
        ? _stock[i].Rounds : _ammo[i].AsInt32();
    private int ReserveAt(int i) => (_exposed & Column.Reserve) == 0
        ? _stock[i].Reserve : _reserve[i].AsInt32();
    private double ReloadAt(int i) => (_exposed & Column.Reload) == 0
        ? _times[i].Reload : _reload[i].AsDouble();

    public int rounds_left(int index)
    {
        EnsureColumns();
        return RoundsAt(index);
    }

    public bool in_stock(int index)
    {
        EnsureColumns();
        return RoundsAt(index) + ReserveAt(index) > 0;
    }

    public double reload_time(int index)
    {
        EnsureColumns();
        return (uint)index < (uint)_slots.Length ? ReloadAt(index) : 0;
    }

    public bool has_round(int index)
    {
        EnsureColumns();
        bool locked = (_exposed & Column.Locked) == 0 ? _times[index].Locked : _locked[index].AsBool();
        if (locked || ReloadAt(index) > 0) return false;
        ref readonly var slot = ref _slots[index];
        return slot.ReserveFeed ? ReserveAt(index) > 0 : slot.Capacity == 0 || RoundsAt(index) > 0;
    }

    // Called at AI decision cadence, in authored order so that a reload can
    // synchronously change the next mount. The stock check precedes payment.
    public bool prepare_supply()
    {
        EnsureColumns();
        bool any = false, exhausted = true;
        foreach (int i in _enabled)
        {
            if (_slots[i].Capacity <= 0) continue;
            any = true;
            int ammo = RoundsAt(i), reserve = ReserveAt(i);
            if (ammo > 0 || reserve > 0) exhausted = false;
            if (ammo != 0 || reserve <= 0 || _slots[i].ReserveFeed || ReloadAt(i) > 0) continue;
            reload_weapon(i);
            EnsureColumns();
        }
        return any && exhausted;
    }

    private WeaponGate GateAt(int i)
    {
        if (!_timesVerified)
        {
            EnsureColumns();
            ReadClockEdits();
        }
        return _gates[i];
    }

    // Publish only after all synchronous callbacks, including loadout changes
    // and owner corrections. Empty kits never have a valid display slot.
    internal void PublishPanel(WarUnitState seat)
    {
        EnsureColumns();
        int slot = seat.slot;
        if ((uint)slot >= (uint)_slots.Length) return;
        if (!_timesVerified) ReadClockEdits();
        var values = _times[slot];
        _timesVerified = false;
        seat.cooldown = values.Ready;
        seat.reload_remaining = values.Reload;
        seat.heat = values.Heat;
        seat.overheated = values.Locked;
        seat.burst_left = JobCount;
    }

    // A normal charged gun may release early. An irradiation needs full
    // charge. Negative results are terminal commands; non-negative values
    // are the next elapsed time and preserve single-tick threshold crossing.
    private const double Keep = -1, Cancel = -2, Release = -3, ReleaseFull = -4;
    private static double ChargeInput(in Hand hand, double delta)
    {
        if (!hand.Ranged && hand.InMelee) return Keep;
        if (!hand.Ranged && (hand.Disabled || hand.Blocked || hand.Broken)) return Cancel;
        if (!hand.Down)
        {
            if (hand.ChargedSlot < 0) return Keep;
            if (hand.ChargedSlot != hand.Index) return Cancel;
            if (hand.Elapsed >= hand.Duration) return ReleaseFull;
            return hand.Stream ? Cancel : Release;
        }
        if (hand.InMelee || hand.Broken || hand.Disabled || (hand.Gate & WeaponGate.Waiting) != 0) return Keep;
        if (hand.Ranged && (hand.Gate & WeaponGate.Fed) == 0) return Keep;
        double elapsed = hand.ChargedSlot == hand.Index ? hand.Elapsed : 0;
        double next = elapsed + delta;
        return elapsed < hand.Duration && next >= hand.Duration - 0.000001 ? Math.Max(next, hand.Duration) : next;
    }

    // Nonnegative results are the fractional cadence carry for this round.
    // A callback changing the other hand invalidates its prepared command.
    private static double TriggerRound(in Hand hand, double switching, double delta)
    {
        if (hand.Disabled || hand.Charging || hand.Blocked || hand.InMelee ||
            (hand.Wrist && hand.Pending) || (hand.Gate & WeaponGate.Waiting) != 0) return -1;
        if (!hand.Resource && (hand.Gate & WeaponGate.Empty) != 0) return -2;
        return hand.Previous > 0 && hand.Previous <= hand.Cooldown && hand.Ranged && hand.CanCarry && switching <= 0
            ? Math.Clamp(delta - hand.Previous, 0, 0.1) : 0;
    }

    // Stages are compiled after playback-rate scaling and charged strike
    // generation. The current sequence and age always come from the actor,
    // including after a correction that skips the local wind-up.
    private readonly record struct Strike(double Start, double End, double Chain,
        double Duration, double Raise, double MoveStart, double MoveEnd,
        double Distance, double Angle, double BoostEnd, double Multiplier, SwingClock Playback, bool Protected,
        double SpinOffset, double SpinRate, double DashSpeed);

    // An attack has a gameplay window and a source clip. Sample the very
    // same time for a hit query, a full rig and a distant instanced rig.
    private readonly record struct SwingClock(double Start, double Windup, double End,
        double PlaybackRate, double ReturnRate)
    {
        internal static SwingClock Compile(GDictionary stage)
        {
            double start = Number(stage, "chargeReleaseTime", Number(stage, "hitStart", 0.2));
            return new(start, Number(stage, "sourceWindup", start), Number(stage, "hitEnd", 0.44),
                Number(stage, "playbackRate", 1), Number(stage, "returnRate", 1));
        }

        internal double Sample(double age)
        {
            if (age < Start) return Windup * age / Math.Max(0.001, Start);
            double tail = Math.Max(0, age - End);
            return Windup + (age - Start + tail * (ReturnRate - 1)) * PlaybackRate;
        }
    }

    // A replica can draw several frames between network samples. Extrapolate
    // only its pose, never the hit window, contact serial, cooldown or AI.
    private long _drawSerial;
    private int _drawCombo = -1, _drawSlot;
    private double _drawAge;
    private bool SameDrawStrike => _drawCombo >= 0 && combo == _drawCombo &&
        serial == _drawSerial && combo_slot == _drawSlot;
    public double visual_swing_age => SameDrawStrike ? Math.Max(combo_age, _drawAge) : combo_age;

    internal void AdvanceSwingPose(double delta, bool remote)
    {
        if (!remote || combo < 0)
        {
            _drawCombo = -1;
            return;
        }
        double duration = special_stage.Count > 0 ? Number(special_stage, "animationDuration", 1.2)
            : HasStrike(combo_slot, combo) ? _strikes[combo_slot][combo].Duration : combo_age;
        double age = SameDrawStrike ? Math.Max(_drawAge + delta, combo_age) : combo_age;
        _drawAge = Math.Min(age, Math.Min(duration, combo_age + .15));
        _drawSerial = serial;
        _drawCombo = combo;
        _drawSlot = combo_slot;
    }

    public double swing_time()
    {
        double age = visual_swing_age;
        if (special_stage.Count != 0) return SwingClock.Compile(special_stage).Sample(age);
        return HasStrike(combo_slot, combo) ? _strikes[combo_slot][combo].Playback.Sample(age) : age;
    }

    internal bool CanSampleSwing => HasStrike(combo_slot, combo) && special_stage.Count == 0 &&
        visual_swing_age >= _strikes[combo_slot][combo].Raise;
    private Strike[][] _strikes = [];

    private static double Number(GDictionary source, Variant key, double defaultValue) =>
        source.TryGetValue(key, out var value) ? value.AsDouble() : defaultValue;

    public void define_melee(int index, GArray stages, GDictionary full, GDictionary ordinary,
        double boostDuration, double defaultPercent, double speed)
    {
        int count = stages.Count;
        var set = new Strike[count + (ordinary.Count == 0 ? 0 : 2)];
        for (int i = 0; i < set.Length; ++i)
        {
            using var normal = i < count ? stages[i].AsGodotDictionary() : null;
            var stage = normal ?? (i == count ? full : ordinary);
            double end = Number(stage, "additionalMovementEnd", 0.24 / speed);
            double startHit = Number(stage, "hitStart", 0.24);
            double chain = i + 1 < count && !stage.ContainsKey("chargeReleaseTime")
                ? Number(stage, "hitEnd", 0.4) + 0.08 / speed : double.PositiveInfinity;
            double spin = Number(stage, "spinDegrees", 0) * Math.PI / 180;
            double duration = Math.Max(.001, Number(stage, "spinDuration", .36));
            set[i] = new Strike(startHit, spin != 0 ? startHit + duration : Number(stage, "hitEnd", 0.44), chain,
                Number(stage, "animationDuration", 1.2), Number(stage, "chargeReleaseTime", 0),
                Number(stage, "additionalMovementStart", 0), Number(stage, "additionalMovementEnd", 0),
                Number(stage, "additionalMovementBaseDistance", 0) * 26,
                Number(stage, "additionalMovementDirection", 0) * (Math.PI / 180),
                double.IsNaN(boostDuration) ? Math.Min(end, startHit) : Number(stage, "additionalMovementStart", 0) + boostDuration / speed,
                1 + Number(stage, "boostLungeSpeedPercent", defaultPercent) / 100.0,
                SwingClock.Compile(stage), Flag(stage, "chargedMelee") || Flag(stage, "resistsClashAndTackle"),
                Number(stage, "spinOffsetDegrees", 145) * Math.PI / 180, spin / duration, Number(stage, "dashSpeed", 0));
        }
        _strikes[index] = set;
    }

    private bool HasStrike(int slot, int stage) =>
        (uint)slot < (uint)_strikes.Length && _strikes[slot] is { } set && (uint)stage < (uint)set.Length;

    // Mobility actions reuse the slot clock and replicated animation but never
    // create a melee contact, counter or blade emitter.
    internal double DashSpeed => HasStrike(combo_slot, combo) && special_stage.Count == 0
        ? _strikes[combo_slot][combo].DashSpeed : 0;
    internal bool IsDashSlot(int index) => HasStrike(index, 0) && _strikes[index][0].DashSpeed > 0;

    // Replicas know the combo index even if they never played the wind-up.
    // Holding charge or using a special finisher does not protect a strike.
    internal bool ProtectedSwing => HasStrike(combo_slot, combo) && _strikes[combo_slot][combo].Protected &&
        special_stage.Count == 0;

    // Bit 0 = contact, bit 1 = buffered combo, bit 2 = recovery.
    private static int StrikeActions(double previous, double age, double start, double end, double duration, double chain)
    {
        // A fast, short strike may cross its entire contact window in a single tick.
        int result = age >= start && (age <= end || previous < start) ? 1 : 0;
        if (age >= chain) return result | 2;
        return age >= duration ? result | 4 : result;
    }

    // Delayed lunges use 60 Hz source frames serialized to six decimals.
    // Snap only within the rounding error at a boundary (e.g. 28/60 = 0.466667).
    private static double LungeAge(in Strike s, double elapsed) =>
        elapsed - s.Raise + (s.MoveStart > 0 ? 0.0000005 : 0);

    public double lunge_multiplier(int slot, int stage, double elapsed)
    {
        if (!HasStrike(slot, stage)) return 1;
        ref readonly Strike s = ref _strikes[slot][stage];
        double age = LungeAge(s, elapsed);
        return age >= s.MoveStart && age < s.BoostEnd ? s.Multiplier : 1;
    }

    public Vector2 lunge_velocity(int slot, int stage, double elapsed, double facing)
    {
        TryLunge(slot, stage, elapsed, false, facing, out _, out Vector2 velocity);
        return velocity;
    }

    public Vector2 special_velocity(GDictionary stage, double elapsed, double facing)
    {
        double age = elapsed - Number(stage, "chargeReleaseTime", 0);
        double start = Number(stage, "additionalMovementStart", 0);
        double end = Number(stage, "additionalMovementEnd", 0);
        if (age < start || age >= end) return Vector2.Zero;
        return _scene.Call(StrikeVector, facing + Number(stage, "additionalMovementDirection", 0) * (Math.PI / 180),
            26 * Number(stage, "additionalMovementBaseDistance", 0), end - start).AsVector2();
    }

    internal bool TryLunge(int slot, int stage, double elapsed, bool boosting, double facing,
        out double multiplier, out Vector2 velocity)
    {
        multiplier = 1;
        velocity = Vector2.Zero;
        if (!HasStrike(slot, stage)) return false;
        ref readonly Strike s = ref _strikes[slot][stage];
        double age = LungeAge(s, elapsed);
        if (boosting) multiplier = lunge_multiplier(slot, stage, elapsed);
        if (age >= s.MoveStart && age < s.MoveEnd)
            // Match the engine's exact float rotation and division. CLR trig
            // can differ by one ULP and diverge after repeated contacts.
            velocity = _scene.Call(StrikeVector, facing + s.Angle, s.Distance, s.MoveEnd - s.MoveStart).AsVector2();
        return true;
    }

    // Compile one burst at loadout time. The active queue stays in the scene:
    // remote takeover can replace a whole job or its payload between shots.
    public GArray compile_sequence(int count, double interval, double windup, double recovery,
        double cadence, GArray schedule, int mounts, bool mortar, double channel, double shootingSpeed)
    {
        // Cadence and the burst lockout are authored in real seconds. Only
        // shift the clip's release point, keeping subsequent shots spaced.
        double cooldown = Math.Max(0.01, Math.Max(cadence, windup + (count - 1) * interval + recovery));
        windup /= shootingSpeed;
        double lead = 0;
        if (mortar)
        {
            // Skip the mortar pose lead-in, not the interval between shells.
            cooldown = Math.Max(cooldown, channel);
            windup = 0;
            if (schedule.Count > 0)
            {
                using var first = schedule[0].AsGodotDictionary();
                lead = Math.Max(0, Number(first, "time", 0));
            }
        }
        var offsets = new double[count];
        int[] barrels = mounts > 0 ? new int[count] : [];
        for (int i = 0; i < count; i++)
        {
            double offset = i * interval;
            int barrel = i;
            if (i < schedule.Count)
            {
                using var tick = schedule[i].AsGodotDictionary();
                offset = Number(tick, "time", lead + offset) - lead;
                if (mounts > 0) barrel = (int)Number(tick, "barrel", i);
            }
            offsets[i] = windup + offset;
            if (mounts > 0) barrels[i] = ((barrel % mounts) + mounts) % mounts;
        }
        return [cooldown, lead, offsets, barrels];
    }

    public WarWeaponControllerBattery compile_battery(Godot.Collections.Array mounts, bool fixedMounts, double period)
    {
        var bank = new WarWeaponControllerBattery();
        bank.Setup(mounts, fixedMounts, period);
        return bank;
    }

    private bool BeginReload(int index)
    {
        ref readonly Slot slot = ref _slots[index];
        if (index == charge_slot || index == secondary_charge_slot ||
            (GateAt(index) & WeaponGate.Reload) == 0) return false;
        StoreClock(index, _times[index] with { Reload = slot.Reload });
        return true;
    }

    // Costs are paid once at discharge (after broken mounts and cancelled
    // volleys have been filtered), even if several linked muzzles emit.
    public bool discharge(int index, double heat)
    {
        if (!_timesVerified)
        {
            EnsureColumns();
            ReadClockEdits();
        }
        return SpendRound(index, heat);
    }

    private bool SpendRound(int index, double heat)
    {
        if (_state.invulnerable != 0) _state.invulnerable = 0;
        var feed = _stock[index];
        if (feed.Capacity > 0)
        {
            if (feed.Rounds > 0) feed = feed with { Rounds = feed.Rounds - 1 };
            else if (feed.Direct && feed.Reserve > 0) feed = feed with { Reserve = feed.Reserve - 1 };
            else return false;
        }
        var clock = _times[index];
        if (!double.IsNaN(heat))
        {
            double temperature = clock.Heat + heat;
            clock = clock with { Heat = Math.Min(100, temperature), Locked = temperature >= 100 || clock.Locked };
        }
        Store(index, WeaponResult.Resolve(clock, feed));
        return true;
    }

    public void supply(double delta, double interval, GDictionary fractions)
    {
        supply_elapsed += delta;
        int rounds = (int)Math.Floor((supply_elapsed + 0.000001) / interval);
        if (rounds <= 0) return;
        supply_elapsed = Math.Max(0, supply_elapsed - rounds * interval);
        EnsureColumns();
        ReadClockEdits();
        int tool = _tool;
        for (int i = 0; i < _slots.Length; ++i)
        {
            ref readonly Slot slot = ref _slots[i];
            if (i == tool)
            {
                int roundsLeft = Math.Min(slot.Capacity,
                    _stock[i].Rounds + rounds * (int)Math.Ceiling(slot.Capacity / 5.0));
                if (roundsLeft != _stock[i].Rounds)
                    Store(i, WeaponResult.Resolve(_times[i], _stock[i] with { Rounds = roundsLeft }));
                continue;
            }
            double remainder = fractions.TryGetValue(i, out var value) ? value.AsDouble() : 0;
            double amount = remainder + (slot.ReserveFeed ? slot.Limit / 5.0 : slot.Capacity) * rounds * 2.0;
            int whole = (int)Math.Floor(amount + 0.000001);
            int next = Math.Min(slot.Limit, _stock[i].Reserve + whole);
            if (next != _stock[i].Reserve)
                Store(i, WeaponResult.Resolve(_times[i], _stock[i] with { Reserve = next }));
            fractions[i] = next == slot.Limit ? 0.0 : amount - whole;
        }
    }

    public bool pickup(bool preview, int tool, GDictionary fractions)
    {
        EnsureColumns();
        ReadClockEdits();
        bool changed = false;
        for (int i = 0; i < _slots.Length; ++i)
        {
            ref readonly Slot slot = ref _slots[i];
            if (i == tool || slot.Limit <= 0 || !slot.Ranged || slot.Capacity <= 0) continue;
            int current = _stock[i].Reserve;
            if (current >= slot.Limit) continue;
            if (preview) return true;
            int next = Math.Min(slot.Limit, current + (int)Math.Ceiling(slot.Limit * 0.25));
            Store(i, WeaponResult.Resolve(_times[i], _stock[i] with { Reserve = next }));
            if (next == slot.Limit) fractions.Remove(i);
            _empty[i] = false;
            changed = true;
        }
        return changed;
    }
}
