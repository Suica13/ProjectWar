using System;

namespace ProjectWar.Battle;

/// <summary>One compact action pass over the current column bindings. Input
/// links may originate from another grid (replica/prediction). This buffer
/// retains no bindings after execution. Effects never run speculatively.</summary>
internal sealed class UnitActionBatch
{
    private readonly record struct Binding(UnitColumns Data, int Slot, double Settle,
        double Speed, double Grace, bool Authority);
    private Binding[] _links = [];
    private int _count;
    private double _delta;
    internal Plan[] Rows = [];
    internal readonly Action Compute;
    internal UnitActionBatch() => Compute = Execute;

    internal void Begin(int count, double dt)
    {
        if (Rows.Length < count)
        {
            Rows = new Plan[count];
            _links = new Binding[count];
        }
        _count = count;
        _delta = dt;
    }

    internal void Bind(int row, UnitColumns data, int slot, double settle,
        double speed, double grace, bool authority)
        => _links[row] = new(data, slot, settle, speed, grace, authority);

    internal struct Plan
    {
        internal ClockInput Start;
        internal ClockResult Clock;
        internal Command Command;
        internal Ability Ability;
        internal bool HasRecovery;
        internal RecoveryInput RecoveryInput;
        internal Recovery Recovery;
    }

    private void Execute()
    {
        for (int row = 0; row < _count; ++row)
        {
            var link = _links[row];
            var data = link.Data;
            int i = link.Slot;
            ref var plan = ref Rows[row];
            plan.Start = ClockInput.Read(data, i, link.Settle);
            plan.Clock = plan.Start.Evaluate(_delta);
            plan.Command = Command.Read(data, i, plan.Clock.Now.Time);
            plan.Ability = plan.Command.Evaluate(_delta);
            var recovery = RecoveryInput.Read(data, i, link.Authority, link.Speed, link.Grace);
            plan.HasRecovery = recovery.Pending;
            if (plan.HasRecovery)
            {
                plan.RecoveryInput = recovery;
                plan.Recovery = recovery.Evaluate(_delta);
            }
        }
        Array.Clear(_links, 0, _count);
    }

    private static double Decay(double value, double dt) => Math.Max(0, value - dt);

    internal enum TransitionKind : byte { None, Loss, Entry, Recall }
    internal readonly record struct Clock(double Time, double Invulnerability)
    {
        internal static Clock Advance(double time, double invulnerability, double dt) =>
            new(time + dt, Decay(invulnerability, dt));
    }
    internal readonly record struct ClockResult(Clock Now, double Flash, double Cooldown, double Tackle,
        TransitionKind Kind, double Elapsed, double Remaining, bool Settled);
    internal readonly record struct ClockInput(double Time, double Protection, double Flash, double Cooldown,
        double Tackle, bool Dead, double DeathAge, double Respawn, double Entry, double Settle, double Recall)
    {
        internal static ClockInput Read(UnitColumns data, int i, double settle) =>
            new(data.sim_time[i], data.invulnerable[i], data.flash[i], data.tackle_cooldown[i],
                data.tackle_remaining[i], data.hp[i] <= 0, data.Other[i].death_age, data.Other[i].respawn_remaining,
                data.entry_remaining[i], settle, data.Other[i].emergency_return_remaining);

        internal ClockResult Evaluate(double dt)
        {
            TransitionKind kind = Dead ? TransitionKind.Loss : Entry > 0 ? TransitionKind.Entry :
                Recall >= 0 ? TransitionKind.Recall : TransitionKind.None;
            double left = kind switch
            {
                TransitionKind.Loss => Decay(Respawn, dt),
                TransitionKind.Entry => Decay(Entry, dt),
                TransitionKind.Recall => Decay(Recall, dt),
                _ => 0
            };
            return new(Clock.Advance(Time, Protection, dt), Decay(Flash, dt), Decay(Cooldown, dt),
                Decay(Tackle, dt), kind, DeathAge + dt, left, Entry > Settle && left <= Settle);
        }
    }

    internal const int Tap = 1, SystemPhase = 2, FormPhase = 4;
    internal readonly record struct Ability(double Skill, double Form, double Evasion, bool BoostHeld, int Phases);
    internal readonly record struct Command(double Skill, double Form, double Evasion, bool BoostHeld,
        bool Boost, bool TapReady, bool Disabled, bool System, bool FormEdge)
    {
        internal static Command Read(UnitColumns data, int i, double time)
        {
            ref readonly var s = ref data.Other[i];
            bool disabled = !s.has_actions && !s.active_system && s.detonation_remaining < 0 &&
                !s.flying && !s.transformed;
            bool system = data.hp[i] <= 0 || s.active_system || s.detonation_remaining >= 0 ||
                s.skill_held || s.skill_charge != 0 || s.charging_id.Length != 0 || s.order_system ||
                s.order_boost_system || (s.order_transform && s.has_ejection);
            bool form = s.flying || s.order_flight != s.flight_held || s.order_transform != s.transform_held;
            return new(s.skill_cooldown, s.form_cooldown, s.evasion, s.boost_held, data.order_boost[i],
                time >= s.evade_until, disabled, system, form);
        }

        internal Ability Evaluate(double dt)
        {
            int phases = Boost && !BoostHeld && TapReady ? Tap : 0;
            if (System) phases |= SystemPhase | FormPhase;
            else if (FormEdge) phases |= FormPhase;
            return new(Skill < 0 ? Skill : Decay(Skill, dt), Decay(Form, dt), Decay(Evasion, dt),
                Disabled ? BoostHeld : Boost, Disabled ? 0 : phases);
        }
    }

    internal readonly record struct RecoveryInput(double Stun, double Protection, bool Down,
        double Delay, double Dp, double Burn, double Tick, bool Authority, double Speed, double Grace)
    {
        internal static RecoveryInput Read(UnitColumns d, int i, bool authority, double speed, double grace)
        {
            ref readonly var s = ref d.Other[i];
            return new(d.stun_remaining[i], s.protection, s.knocked_down, s.dp_delay, d.dp[i],
                s.burn_remaining, s.burn_tick, authority, speed, grace);
        }
        internal bool Pending => Stun > 0 || Protection > 0 || Delay > 0 || Dp > 0 || Burn > 0;
        internal Recovery Evaluate(double dt) =>
            Recover(dt, Stun, Protection, Down, Delay, Dp, Burn, Tick, Authority, Speed, Grace);
    }

    internal readonly record struct Recovery(double Stun, double Protection, bool Down,
        double Delay, double Dp, double Burn, double Tick, double Damage);

    // Return the exact elapsed burn slice, including a short final tick. Only
    // authority accumulates damage. Clients still advance the duration locally.
    internal static Recovery Recover(double delta, double stun, double protection, bool down,
        double delay, double dp, double burn, double accumulator, bool authority,
        double recovery, double grace)
    {
        bool stoodUp = stun > 0 && stun <= delta;
        protection = stoodUp && down ? grace : Decay(protection, delta);
        stun = Decay(stun, delta);
        delay = Decay(delay, delta);
        if (stoodUp)
        {
            dp = delay = 0;
            down = false;
        }
        else if (delay == 0 && stun <= 0)
            dp = Math.Max(0, dp - recovery * delta);
        double slice = Math.Min(burn, delta);
        burn = Decay(burn, delta);
        double damage = 0;
        if (slice > 0 && authority)
        {
            accumulator += slice;
            if (accumulator >= 0.25 || burn == 0)
            {
                damage = 200 * accumulator;
                accumulator = 0;
            }
        }
        return new Recovery(stun, protection, down, delay, dp, burn, accumulator, damage);
    }
}
