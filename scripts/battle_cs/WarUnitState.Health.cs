using System;
using static ProjectWar.Battle.UnitActionBatch;
using Godot;

namespace ProjectWar.Battle;

public partial class WarUnitState
{
    // Changes only when the active hull is configured, including pilot swaps.
    public double hit_radius_squared { get; set; } = 1600.0;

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
    internal void StepHealth(double delta, in Plan plan = default)
    {
        if (hp > 0) recovery_field?.Call(RecoverField, delta);
        if (!recovery_pending) return;
        // Ownership can change mid-match. Query authority only on burn ticks.
        bool authority = burn_remaining > 0 && hp > 0 && Body.GetParent().Get(Authority).AsBool();
        var input = RecoveryInput.Read(_data, _row, authority, _dpSpeed, _knockdownGrace);
        var result = plan.HasRecovery && plan.RecoveryInput == input ? plan.Recovery : input.Evaluate(delta);
        double loss = ApplyHealth(result, out bool cleared);
        if (cleared) _displayNode.Set(ClearClip, "");
        if (loss > 0) _healthNode.Call(BurnPulse, loss);
    }

    // Owner replication and isolated editor updates share the exact same turn.
    public void step_health(double delta) => StepHealth(delta);

    private double AdvanceHealth(double delta, bool authority, double speed, double grace, out bool cleared)
    {
        var input = RecoveryInput.Read(_data, _row, hp > 0 && authority, speed, grace);
        return ApplyHealth(input.Evaluate(delta), out cleared);
    }

    private double ApplyHealth(in Recovery r, out bool cleared)
    {
        bool stunned = stun_remaining > 0;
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
