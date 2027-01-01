using System;
using Godot;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarWeaponController
{
    private readonly record struct Burst(double[] Times, bool Immediate, bool Indexed, bool Charging);
    private sealed record StandardGun(GDictionary Baseline, string Clip, double Duration, Restraint Conditions);

    private static readonly StringName EmitDirect = "_emit";
    private static readonly Variant Guidance = "guidance_target", RoundIndex = "round_index",
        ChargeAge = "charge_elapsed", Station = "station";

    public long native_triggers { get; private set; }
    public long scripted_triggers { get; private set; }

    private Burst[] _burst = [];
    private StandardGun?[] _standard = [];
    private GArray _activeSources = null!, _freeRounds = null!;

    public void bind_triggers(GArray active, GArray pool)
    {
        _activeSources = active;
        _freeRounds = pool;
        _burst = new Burst[_slots.Length];
        _standard = new StandardGun?[_slots.Length];
    }

    public void define_burst(int index, double[] times, bool immediate, bool standard,
        string clip, double duration)
    {
        _burst[index] = new(times, immediate, _handling[index].FixedBarrels, _slots[index].Charge > 0);
        if (!standard) return;

        // Keep mutable editor/owner aliases live. Compare only at trigger time,
        // never for held automatic fire between rounds. Nested combat data is
        // shared with the source just as it is on a normal shallow-copy shot.
        using var entry = _activeSources[index];
        using var source = entry.AsGodotDictionary();
        _standard[index] = new(source.Duplicate(), clip, duration, Inspect(source));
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
                    rig.attack_time = 0;
                }
                Schedule(index, shot, -1, _burst[index], gun.Conditions);
                return true;
            }
        }

        ++scripted_triggers;
        _timesVerified = false;
        using var response = _scene.Call(CommitTrigger, index, charged, empty);
        bool accepted = response.VariantType == Variant.Type.Array || response.AsBool();
        if (response.VariantType == Variant.Type.Array)
        {
            using var details = response.AsGodotArray();
            using var payload = details[0];
            using var shot = payload.AsGodotDictionary();
            using var offsets = details[2];
            // A draft can replace its plan without resetting the whole unit.
            var plan = new Burst(offsets.AsFloat64Array(), details[3].AsBool(),
                details[4].AsBool(), details[5].AsBool());
            Schedule(index, shot, details[1].AsInt32(), plan);
        }
        EnsureColumns();
        ready = accepted && (uint)index < (uint)_slots.Length ? ReadyAt(index) : 0;
        return accepted;
    }

    private void Schedule(int index, GDictionary shot, int station, in Burst burst, Restraint conditions = Restraint.CheckLive)
    {
        long group = ++_nextGroup;
        for (int number = 0; number < burst.Times.Length; ++number)
        {
            double delay = burst.Times[number];
            if ((station >= 0 || burst.Immediate) && delay <= 0)
            {
                _scene.Call(EmitDirect, index, shot, station, number, false);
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
