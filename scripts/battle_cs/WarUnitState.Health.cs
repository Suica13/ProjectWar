using System;
using Godot;

namespace ProjectWar.Battle;

public partial class WarUnitState
{
    private static readonly StringName RecoverField = "recover", ClearClip = "state_clip",
        BurnPulse = "_burn_pulse";
    private double _dpSpeed = 500, _knockdownGrace = 3;
    public bool supplying { get; set; }
    public Node? recovery_field { get; set; }
    public bool field_active => recovery_field != null;
    public bool recovery_pending => stun_remaining > 0 || protection > 0 || dp_delay > 0 ||
                                    dp > 0 || burn_remaining > 0;

    public void configure_recovery(double speed, double grace)
    {
        _dpSpeed = speed;
        _knockdownGrace = grace;
    }

    // The field owns both the visible charge and the interception volume.
    // Recover it before the hull, even on frames with no stagger or burn.
    internal void StepHealth(double delta)
    {
        if (hp > 0) recovery_field?.Call(RecoverField, delta);
        if (!recovery_pending) return;
        // Ownership can change mid-match. Query authority only on burn ticks.
        bool authority = burn_remaining > 0 && hp > 0 && Body.GetParent().Get(Authority).AsBool();
        double loss = AdvanceHealth(delta, authority, _dpSpeed, _knockdownGrace, out bool cleared);
        if (cleared) _displayNode.Set(ClearClip, "");
        if (loss > 0) _healthNode.Call(BurnPulse, loss);
    }

    // Owner replication and isolated editor updates share the exact same turn.
    public void step_health(double delta) => StepHealth(delta);

    private readonly record struct Recovery(double Stun, double Protection, bool Down,
        double Delay, double Dp, double Burn, double Tick, double Damage);

    // Return the exact elapsed burn slice, including a short final tick. Only
    // authority accumulates damage. Clients still advance the duration locally.
    private static Recovery Recover(double delta, double stun, double protection, bool down,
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

    private double AdvanceHealth(double delta, bool authority, double speed, double grace, out bool cleared)
    {
        bool stunned = stun_remaining > 0;
        var r = Recover(delta, stun_remaining, protection, knocked_down, dp_delay, dp,
            burn_remaining, burn_tick, hp > 0 && authority, speed, grace);
        stun_remaining = r.Stun;
        protection = r.Protection;
        knocked_down = r.Down;
        dp_delay = r.Delay;
        dp = r.Dp;
        burn_remaining = r.Burn;
        burn_tick = r.Tick;
        double loss = r.Damage > 0 ? Math.Min(hp, r.Damage) : 0;
        if (loss > 0) hp -= loss;
        cleared = stunned && r.Stun == 0;
        return loss;
    }

    // Diagnostic adapters only. Live steps never marshal return arrays.
    public double[] advance_health(double delta, bool authority, double speed, double grace)
    {
        double loss = AdvanceHealth(delta, authority, speed, grace, out bool cleared);
        return Reply([cleared ? 1 : 0, loss]);
    }

    public double[] recover(double delta, double stun, double protection, bool down,
        double delay, double dp, double burn, double accumulator, bool authority,
        double recovery, double grace)
    {
        var r = Recover(delta, stun, protection, down, delay, dp, burn, accumulator,
            authority, recovery, grace);
        return Reply([r.Stun, r.Protection, r.Down ? 1 : 0, r.Delay, r.Dp, r.Burn, r.Tick, r.Damage]);
    }
}
