using System;
using Godot;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarWeaponController
{
    private readonly record struct Burst(double[] Times, bool Immediate, bool Indexed, bool Charging);
    private sealed record StandardGun(GDictionary Baseline, string Clip, double Duration, Restraint Conditions, bool Independent, double ShootingSpeed);

    private static readonly Variant Guidance = "guidance_target", RoundIndex = "round_index",
        ChargeAge = "charge_elapsed", Station = "station";

    public long native_triggers { get; private set; }
    public long scripted_triggers { get; private set; }

    // Special weapons used to re-import the full schedule, indexed mounts
    // and timings through Variant on every trigger. Rebuild this snapshot only
    // on first use, a slot replacement or an edit to those specific fields.
    private sealed record LaunchData(GodotObject Plan, int Revision, WarWeaponControllerBattery? Battery,
        int[] Barrels, double[] Times, double Cooldown, double Charge, double Start, bool Wrist, double ShootingSpeed);
    private LaunchData?[] _launchData = [];
    private static readonly StringName RevisionKey = "launch_revision";
    private LaunchData Timing(int index)
    {
        var plan = Plan(index);
        int revision = plan.Get(RevisionKey).AsInt32();
        if (_launchData[index] is { } cached && cached.Plan == plan && cached.Revision == revision) return cached;
        using var battery = plan.Get("battery");
        using var barrels = plan.Get("fixed_barrels");
        using var times = plan.Get("offsets");
        return _launchData[index] = new LaunchData(plan, revision, battery.AsGodotObject() as WarWeaponControllerBattery,
            barrels.AsInt32Array(), times.AsFloat64Array(), plan.Get("cooldown").AsDouble(), plan.Get("charge").AsDouble(),
            plan.Get("artillery_start").AsDouble(), plan.Get("wrist").AsBool(), plan.Get("shooting_speed").AsDouble());
    }

    private Burst[] _burst = [];
    private StandardGun?[] _standard = [];
    private GArray _activeSources = null!, _freeRounds = null!;

    public void bind_triggers(GArray active, GArray pool, GArray plans, GArray barrels)
    {
        ReleaseTriggers();
        _activeSources = active;
        _plans = plans;
        _barrels = barrels;
        _freeRounds = pool;
        _burst = new Burst[_slots.Length];
        _launchData = new LaunchData?[_slots.Length];
        _standard = new StandardGun?[_slots.Length];
    }

    public void define_burst(int index, double[] times, bool immediate, bool standard,
        string clip, double duration, bool independent, double shootingSpeed)
    {
        _burst[index] = new(times, immediate, _handling[index].FixedBarrels, _slots[index].Charge > 0);
        if (!standard) return;

        // Keep mutable editor/owner aliases live. Compare only at trigger time,
        // never for held automatic fire between rounds. Nested combat data is
        // shared with the source just as it is on a normal shallow-copy shot.
        using var entry = _activeSources[index];
        using var source = entry.AsGodotDictionary();
        _standard[index] = new(source.Duplicate(), clip, duration, Inspect(source), independent, shootingSpeed);
    }

    // Standard weapons need no script callback to start an animation or create
    // a queued burst. Immediate and deferred rounds use the same ordered loop
    // regardless of how the weapon-specific payload was prepared.
    private bool BeginTrigger(int index, bool charged, bool empty, out double ready)
    {
        if (!charged && !empty && !_state.order_scoped && _standard[index] is { } gun)
        {
            using var entry = _activeSources[index];
            using var active = entry.AsGodotDictionary();
            if (active.RecursiveEqual(gun.Baseline))
            {
                ++native_triggers;
                var rig = _state.Rig;
                if (index == _state.slot && rig.wrist_until >= 0) rig.stop_wrist_fire();
                using var shot = active.Duplicate();
                shot[Guidance] = default;
                ready = Math.Max(_slots[index].Cooldown, channel_remaining);
                if (gun.Clip.Length != 0)
                {
                    if (rig.attack_clip == "EnterPilot") _state.boarding = false;
                    rig.set_attack(gun.Clip, gun.Duration);
                    rig.attack_rate = gun.ShootingSpeed;
                    rig.attack_time = 0;
                }
                Schedule(index, shot, -1, _burst[index], gun.Conditions, gun.Independent);
                return true;
            }
        }

        ++scripted_triggers; // retained profiler key for special/patched payloads
        _timesVerified = false;
        using var gunData = Active(index);
        bool accepted = CommitSpecial(index, gunData, charged, empty, out ready);
        EnsureColumns();
        ready = accepted && (uint)index < (uint)_slots.Length ? ReadyAt(index) : 0;
        return accepted;
    }

    private void Schedule(int index, GDictionary shot, int station, in Burst burst, Restraint conditions = Restraint.CheckLive, bool? independent = null)
    {
        long group = ++_nextGroup;
        for (int number = 0; number < burst.Times.Length; ++number)
        {
            double delay = burst.Times[number];
            if ((station >= 0 || burst.Immediate) && delay <= 0)
            {
                emit_round(index, shot, station, number, false);
                continue;
            }
            // A burst shares one shot payload. Listeners can edit it at the
            // first muzzle, so recheck restrictions on subsequent rounds.
            Enqueue(new DeferredRound
            {
                Time = delay, Slot = index, Shot = shot, Station = station, Group = group,
                Number = station >= 0 || burst.Indexed ? number : -1,
                Age = burst.Charging && delay == burst.Times[0]
                    ? (index == charge_slot ? charge : secondary_charge) : -1,
                // An unpublished, single-round trigger has a known trajectory.
                // Edited queues and later rounds instead inspect the live shot.
                Independent = burst.Times.Length == 1 ? independent : null,
                Conditions = burst.Times.Length == 1 ? conditions : Restraint.CheckLive
            });
        }
    }

    private GDictionary RentRound()
    {
        int top = _freeRounds.Count - 1;
        if (top < 0) return new();
        using var entry = _freeRounds[top];
        _freeRounds.RemoveAt(top);
        return entry.AsGodotDictionary();
    }
}
