using System;
using Godot;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

/// <summary>
/// One controller per combatant. Slot definitions are fixed until the next
/// loadout. The live ammunition and timers remain the same Godot arrays read
/// by the HUD, AI, snapshot encoder and owner prediction. Never advance a
/// private copy after a network correction.
/// </summary>
public partial class WarWeaponController : RefCounted
{
    private readonly record struct Slot(int Capacity, int Limit, bool ReserveFeed,
        bool Thermal, double Reload, bool Ranged,
        double Charge, double Cooldown, bool RepeatMain, bool RepeatSub, bool Wrist,
        bool Immediate);

    private static readonly StringName StrikeVector = "_strike_vector";
    private Node _scene = null!;
    private Slot[] _slots = [];
    private GArray _ammo = null!, _reserve = null!, _ready = null!, _reload = null!,
        _heat = null!, _locked = null!, _empty = null!;

    public void reset_loadout(Node scene, int count)
    {
        _scene = scene;
        _slots = new Slot[count];
        _strikes = new Strike[count][];
    }

    public void define_slot(int index, int capacity, int limit, bool reserveFeed,
        bool thermal, double reload, bool ranged,
        double charge, double cooldown, bool repeatMain, bool repeatSub, bool wrist,
        bool immediate)
    {
        _slots[index] = new Slot(capacity, limit, reserveFeed, thermal,
            reload, ranged, charge, cooldown, repeatMain, repeatSub, wrist, immediate);
    }

    // Only enabled slots take part. Prepare sparse work lists at equip time
    // and whenever a normally hidden slot becomes available. A hybrid weapon
    // participates in both columns, a melee weapon in neither.
    public GArray clock_plan(int[] enabled)
    {
        var thermal = new System.Collections.Generic.List<int>(enabled.Length);
        var magazines = new System.Collections.Generic.List<int>(enabled.Length);
        foreach (int index in enabled)
        {
            ref readonly Slot slot = ref _slots[index];
            if (slot.Thermal) thermal.Add(index);
            if (!slot.ReserveFeed && slot.Capacity > 0) magazines.Add(index);
        }
        return [thermal.ToArray(), magazines.ToArray()];
    }

    public void bind_columns(GArray ammo, GArray reserve, GArray ready,
        GArray reload, GArray heat, GArray locked, GArray empty)
    {
        _ammo = ammo;
        _reserve = reserve;
        _ready = ready;
        _reload = reload;
        _heat = heat;
        _locked = locked;
        _empty = empty;
    }

    // Bits match the scene's InputAction flags. A wrist trigger can fail
    // (for example a damaged mount). Commit it before checking wrist_active
    // for the main hand, and re-check secondary input after mortar aiming.
    [Flags]
    private enum Action
    {
        None = 0, Wrist = 1, PrimaryCharge = 2, PrimaryFire = 4, Buffer = 8,
        SecondaryCharge = 16, SecondaryFire = 32
    }

    public int input_actions(int main, int sub, bool pressMain, bool pressSub,
        bool heldMain, bool heldSub, int chargingMain, int chargingSub,
        bool readyMain, bool readySub, int meleeSlot, bool autoWrist)
    {
        ref readonly Slot primary = ref _slots[main];
        var actions = Action.None;
        if (pressMain || heldMain || chargingMain >= 0)
        {
            if (primary.Charge > 0) actions |= Action.PrimaryCharge;
            else if (pressMain && (!heldMain || (readyMain && primary.RepeatMain)))
            {
                if (meleeSlot < 0) actions |= Action.PrimaryFire;
                else if (!heldMain && meleeSlot == main) actions |= Action.Buffer;
            }
        }
        if (sub >= 0 && (pressSub || heldSub || chargingSub >= 0))
        {
            ref readonly Slot secondary = ref _slots[sub];
            if (secondary.Wrist)
            {
                if (pressSub && (!heldSub || autoWrist)) actions |= Action.Wrist;
            }
            else if (secondary.Charge > 0) actions |= Action.SecondaryCharge;
            else if (pressSub && (!heldSub || (readySub && secondary.RepeatSub)))
                actions |= Action.SecondaryFire;
        }
        return (int)actions;
    }

    // A normal charged gun may release early. An irradiation needs full
    // charge. Negative results are terminal commands; non-negative values
    // are the next elapsed time and preserve single-tick threshold crossing.
    private const double Keep = -1, Cancel = -2, Release = -3, ReleaseFull = -4;
    public double charge_input(int index, int slot, double elapsed, double delta, bool down,
        bool inMelee, bool guarding, bool dead, bool lockedAction, bool broken, bool irradiation)
    {
        ref readonly Slot plan = ref _slots[index];
        if (!plan.Ranged && inMelee) return Keep;
        if (!plan.Ranged && (guarding || dead || lockedAction || broken)) return Cancel;
        if (!down)
        {
            if (slot < 0) return Keep;
            if (slot != index) return Cancel;
            if (elapsed >= plan.Charge) return ReleaseFull;
            return irradiation ? Cancel : Release;
        }
        if (inMelee || broken || guarding || _ready[index].AsDouble() > 0 ||
            _locked[index].AsBool() || _reload[index].AsDouble() > 0) return Keep;
        if (plan.Ranged && _ammo[index].AsInt32() <= 0 &&
            !(plan.ReserveFeed && _reserve[index].AsInt32() > 0)) return Keep;
        if (slot != index) elapsed = 0;
        double next = elapsed + delta;
        return elapsed < plan.Charge && next >= plan.Charge - 0.000001 ? Math.Max(next, plan.Charge) : next;
    }

    // Reuse only the overshoot of a held instant round, never carry idle,
    // reload, switch or burst time into the next trigger.
    public double carry_time(int index, double previous, double delta, double switching)
    {
        ref readonly Slot plan = ref _slots[index];
        return previous > 0 && previous <= plan.Cooldown && plan.Ranged && plan.Immediate && switching <= 0
            ? Math.Clamp(delta - previous, 0, 0.1) : 0;
    }

    // The scene still validates map-dependent restrictions (broken mounts,
    // water, active drones, guidance). Do that before announcing an empty gun.
    public int trigger_state(int index, bool main, bool wristActive, bool charging,
        bool pending, bool disabled, bool resource)
    {
        ref readonly Slot slot = ref _slots[index];
        if (disabled || (slot.Wrist ? charging || pending : main && wristActive) ||
            _ready[index].AsDouble() > 0 || _reload[index].AsDouble() > 0 || _locked[index].AsBool())
            return 0;
        return !resource && slot.Capacity > 0 && _ammo[index].AsInt32() <= 0 &&
            !(slot.ReserveFeed && _reserve[index].AsInt32() > 0) ? 2 : 1;
    }

    // Only a single, non-charging, non-wrist gun reaches this route. Negative
    // results match ROUND_* in weapon_controller.gd. Nonnegative results are
    // the same fractional carry used by the general trigger loop.
    public double single_round(int index, bool secondary, bool held, double previous,
        double delta, double switching)
    {
        ref readonly Slot slot = ref _slots[index];
        if (held && !(secondary ? slot.RepeatSub : slot.RepeatMain)) return -1;
        // The caller handles active charge, resource, wrist, guard and
        // interruption states. Reuse the normal readiness and ammo checks.
        return trigger_state(index, !secondary, false, false, false, false, false) switch
        {
            0 => -2,
            2 => -3,
            _ => carry_time(index, previous, delta, switching)
        };
    }

    // Stages are compiled after playback-rate scaling and charged strike
    // generation. The current sequence and age always come from the actor,
    // including after a correction that skips the local wind-up.
    private readonly record struct Strike(double Start, double End, double Chain,
        double Duration, double Raise, double MoveStart, double MoveEnd,
        double Distance, double Angle, double BoostEnd, double Multiplier);
    private Strike[][] _strikes = [];

    private static double Number(GDictionary source, Variant key, double defaultValue) =>
        source.TryGetValue(key, out var value) ? value.AsDouble() : defaultValue;

    public void define_melee(int index, GArray stages, GDictionary full, GDictionary ordinary,
        double boostDuration, double defaultPercent)
    {
        int count = stages.Count;
        var set = new Strike[count + (ordinary.Count == 0 ? 0 : 2)];
        for (int i = 0; i < set.Length; ++i)
        {
            using var normal = i < count ? stages[i].AsGodotDictionary() : null;
            var stage = normal ?? (i == count ? full : ordinary);
            double end = Number(stage, "additionalMovementEnd", 0.24);
            double startHit = Number(stage, "hitStart", 0.24);
            double chain = i + 1 < count && !stage.ContainsKey("chargeReleaseTime")
                ? Number(stage, "hitEnd", 0.4) + 0.08 : double.PositiveInfinity;
            set[i] = new Strike(startHit, Number(stage, "hitEnd", 0.44), chain,
                Number(stage, "animationDuration", 1.2), Number(stage, "chargeReleaseTime", 0),
                Number(stage, "additionalMovementStart", 0), Number(stage, "additionalMovementEnd", 0),
                Number(stage, "additionalMovementBaseDistance", 0) * 26,
                Number(stage, "additionalMovementDirection", 0) * (Math.PI / 180),
                double.IsNaN(boostDuration) ? Math.Min(end, startHit) : boostDuration,
                1 + Number(stage, "boostLungeSpeedPercent", defaultPercent) / 100.0);
        }
        _strikes[index] = set;
    }

    private bool HasStrike(int slot, int stage) =>
        (uint)slot < (uint)_strikes.Length && _strikes[slot] is { } set && (uint)stage < (uint)set.Length;

    // Bit 0 = contact, bit 1 = buffered combo, bit 2 = recovery. Hits still
    // dispatch through the existing authority path before entering recovery.
    public int melee_actions(int slot, int stage, double age, bool buffered)
    {
        if (!HasStrike(slot, stage)) return -1;
        ref readonly Strike s = ref _strikes[slot][stage];
        int result = age >= s.Start && age <= s.End ? 1 : 0;
        if (buffered && age >= s.Chain) return result | 2;
        return age >= s.Duration ? result | 4 : result;
    }

    internal bool TryLunge(int slot, int stage, double elapsed, bool boosting, double facing,
        out double multiplier, out Vector2 velocity)
    {
        multiplier = 1;
        velocity = Vector2.Zero;
        if (!HasStrike(slot, stage)) return false;
        ref readonly Strike s = ref _strikes[slot][stage];
        double age = elapsed - s.Raise;
        if (boosting && age >= 0 && age < s.BoostEnd) multiplier = s.Multiplier;
        if (age >= s.MoveStart && age < s.MoveEnd)
            // Match the engine's exact float rotation and division. CLR trig
            // can differ by one ULP and diverge after repeated contacts.
            velocity = _scene.Call(StrikeVector, facing + s.Angle, s.Distance, s.MoveEnd - s.MoveStart).AsVector2();
        return true;
    }

    // Compile one burst at loadout time. The active queue stays in the scene:
    // remote takeover can replace a whole job or its payload between shots.
    public GArray compile_sequence(int count, double interval, double windup, double recovery,
        double cadence, GArray schedule, int mounts, bool mortar, double channel)
    {
        double cooldown = Math.Max(0.01, Math.Max(cadence, windup + (count - 1) * interval + recovery));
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

    public int next_station(double[] ready, int cursor, double now)
    {
        for (int i = 0; i < ready.Length; i++)
        {
            int index = (i + cursor) % ready.Length;
            if (ready[index] <= now + 0.000001) return index;
        }
        return -1;
    }

    public bool begin_reload(int index, int charge, int secondaryCharge)
    {
        ref readonly Slot slot = ref _slots[index];
        if (slot.ReserveFeed || slot.Capacity <= 0 || index == charge || index == secondaryCharge ||
            _ammo[index].AsInt32() >= slot.Capacity || _reload[index].AsDouble() > 0 ||
            _reserve[index].AsInt32() <= 0) return false;
        _reload[index] = slot.Reload;
        return true;
    }

    // Costs are paid once at discharge (after broken mounts and cancelled
    // volleys have been filtered), even if several linked muzzles emit.
    public bool discharge(int index, double heat)
    {
        ref readonly Slot slot = ref _slots[index];
        if (slot.Capacity > 0)
        {
            int rounds = _ammo[index].AsInt32();
            if (rounds > 0)
                _ammo[index] = rounds - 1;
            else if (slot.ReserveFeed && _reserve[index].AsInt32() > 0)
                _reserve[index] = _reserve[index].AsInt32() - 1;
            else
                return false;
        }
        if (!double.IsNaN(heat))
        {
            double temperature = _heat[index].AsDouble() + heat;
            if (temperature >= 100)
            {
                _heat[index] = 100;
                _locked[index] = true;
            }
            else
                _heat[index] = temperature;
        }
        return true;
    }

    // On a timed reload the transfer must happen before the reloadEnd
    // event, even when the magazine has been changed by reconciliation.
    public void complete_reload(int index)
    {
        int loaded = _ammo[index].AsInt32();
        int reserve = _reserve[index].AsInt32();
        int transfer = Math.Min(_slots[index].Capacity - loaded, reserve);
        _ammo[index] = loaded + transfer;
        _reserve[index] = reserve - transfer;
        _empty[index] = false;
    }

    public void supply(int rounds, int tool, GDictionary fractions)
    {
        for (int i = 0; i < _slots.Length; ++i)
        {
            ref readonly Slot slot = ref _slots[i];
            if (i == tool)
            {
                _ammo[i] = Math.Min(slot.Capacity,
                    _ammo[i].AsInt32() + rounds * (int)Math.Ceiling(slot.Capacity / 5.0));
                continue;
            }
            double remainder = fractions.TryGetValue(i, out var value) ? value.AsDouble() : 0;
            double amount = remainder + (slot.ReserveFeed ? slot.Limit / 5.0 : slot.Capacity) * rounds * 2.0;
            int whole = (int)Math.Floor(amount + 0.000001);
            int next = Math.Min(slot.Limit, _reserve[i].AsInt32() + whole);
            _reserve[i] = next;
            fractions[i] = next == slot.Limit ? 0.0 : amount - whole;
        }
    }

    public bool pickup(bool preview, int tool, GDictionary fractions)
    {
        bool changed = false;
        for (int i = 0; i < _slots.Length; ++i)
        {
            ref readonly Slot slot = ref _slots[i];
            if (i == tool || slot.Limit <= 0 || !slot.Ranged || slot.Capacity <= 0) continue;
            int current = _reserve[i].AsInt32();
            if (current >= slot.Limit) continue;
            if (preview) return true;
            int next = Math.Min(slot.Limit, current + (int)Math.Ceiling(slot.Limit * 0.25));
            _reserve[i] = next;
            if (next == slot.Limit) fractions.Remove(i);
            _empty[i] = false;
            changed = true;
        }
        return changed;
    }
}
