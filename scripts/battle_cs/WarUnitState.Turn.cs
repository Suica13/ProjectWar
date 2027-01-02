using Godot;
using static ProjectWar.Battle.UnitActionBatch;

namespace ProjectWar.Battle;

/// <summary>
/// One authoritative set of clocks and physical state per seat. The scene and
/// replication adapters read and write these fields directly. There is no
/// second copy to invalidate on respawn, changing kit or joining a match.
/// </summary>
public partial class WarUnitState
{
    public bool boarding { get; set; }
    public double tool_motion { get; set; } = -1;
    public bool carrying { get; set; }
    public string terrain_kind { get; set; } = "ground";
    public bool in_space { get => Data.in_space; set => Set(ref Data.in_space, value, Key.in_space); }
    public bool submerged { get => Data.submerged; set => Set(ref Data.submerged, value, Key.submerged); }
    public double elevation { get => Data.elevation; set => Set(ref Data.elevation, value, Key.elevation); }
    public double tackle_direction { get => Data.tackle_direction; set => Set(ref Data.tackle_direction, value, Key.tackle_direction); }
    public Vector2 knockback { get => Data.knockback; set => Set(ref Data.knockback, value, Key.knockback); }
    public int slot { get => Data.slot; set => Set(ref Data.slot, value, Key.slot); }
    public int secondary_slot { get => Data.secondary_slot; set => Set(ref Data.secondary_slot, value, Key.secondary_slot); }
    public int team { get => _data.team[_row]; set => Set(ref _data.team[_row], value, Key.team); }
    public double maximum_hp { get; set; } = 1;
    internal double TargetWeight => 0.7 + hp / System.Math.Max(1, maximum_hp);
    internal bool CanTarget => !exploded && !awaiting_deployment && hp > 0;
    public double hp { get => _data.hp[_row]; set => Set(ref _data.hp[_row], value, Key.hp); }
    public double entry_remaining { get => _data.entry_remaining[_row]; set => Set(ref _data.entry_remaining[_row], value, Key.entry_remaining); }
    public double exit_remaining { get => Data.exit_remaining; set => Set(ref Data.exit_remaining, value, Key.exit_remaining); }
    public double emergency_return_remaining { get => Data.emergency_return_remaining; set => Set(ref Data.emergency_return_remaining, value, Key.emergency_return_remaining); }
    public double tackle_remaining { get => _data.tackle_remaining[_row]; set => _data.tackle_remaining[_row] = value; }
    public double tackle_cooldown { get => _data.tackle_cooldown[_row]; set => _data.tackle_cooldown[_row] = value; }
    public double sim_time { get => _data.sim_time[_row]; set => _data.sim_time[_row] = value; }
    public double flash { get => _data.flash[_row]; set => _data.flash[_row] = value; }
    public double invulnerable { get => _data.invulnerable[_row]; set => _data.invulnerable[_row] = value; }
    public double facing { get => _data.facing[_row]; set => Set(ref _data.facing[_row], value, Key.facing); }
    public double boost_heat { get => _data.boost_heat[_row]; set => Set(ref _data.boost_heat[_row], value, Key.boost_heat); }
    public double dp { get => _data.dp[_row]; set => Set(ref _data.dp[_row], value, Key.dp); }
    public double burn_remaining { get => Data.burn_remaining; set => Set(ref Data.burn_remaining, value, Key.burn_remaining); }
    public double stun_remaining { get => _data.stun_remaining[_row]; set => Set(ref _data.stun_remaining[_row], value, Key.stun_remaining); }
    public double shield_hp { get => _data.shield_hp[_row]; set => Set(ref _data.shield_hp[_row], value, Key.shield_hp); }
    public double death_age { get => Data.death_age; set => Data.death_age = value; }
    public double respawn_remaining { get => Data.respawn_remaining; set => Data.respawn_remaining = value; }
    public bool awaiting_deployment { get => _data.awaiting_deployment[_row]; set => Set(ref _data.awaiting_deployment[_row], value, Key.awaiting_deployment); }
    public bool exploded { get => _data.exploded[_row]; set => Set(ref _data.exploded[_row], value, Key.exploded); }
    public bool boosting { get => Data.boosting; set => Set(ref Data.boosting, value, Key.boosting); }
    public bool boost_exhausted { get => Data.boost_exhausted; set => Set(ref Data.boost_exhausted, value, Key.boost_exhausted); }
    public bool guarding { get => Data.guarding; set => Set(ref Data.guarding, value, Key.guarding); }
    public bool variable_terrain { get => Data.variable_terrain; set => Set(ref Data.variable_terrain, value, Key.variable_terrain); }
    public bool is_player { get => _data.is_player[_row]; set => Set(ref _data.is_player[_row], value, Key.is_player); }
    public int parked_by { get => Data.parked_by; set => Set(ref Data.parked_by, value, Key.parked_by); }
    public int actor_id { get => _data.actor_id[_row]; set => Set(ref _data.actor_id[_row], value, Key.actor_id); }
    public long owner_peer { get => _data.owner_peer[_row]; set => Set(ref _data.owner_peer[_row], value, Key.owner_peer); }
    public long simulation_steps { get; private set; }
    public Godot.Collections.Dictionary clash { get; set; } = new();
    // These two flags belong to this viewer and are never replicated.
    public double fog_visibility { get => Data.fog_visibility; set => Set(ref Data.fog_visibility, value, Key.fog_visibility); }
    public bool presentation_active { get => Data.presentation_active; set => Set(ref Data.presentation_active, value, Key.presentation_active); }
    private double _settle;
    internal CharacterBody2D Body { get; private set; } = null!;
    private Node _healthNode = null!, _actionNode = null!;
    private Node2D _displayNode = null!;
    internal Node2D Display => _displayNode;
    public WarLayerBatch? draw_rig { get; set; }
    private GodotObject? _terrain;
    private WarMotorKernel _motor = null!;
    internal WarMotorKernel Motor => _motor;
    internal Vector2 AdjustGround(Vector2 start, Vector2 end)
    {
        if (!_surface.HasRelief || start == end) return end;
        after_move(start);
        return Body.Position;
    }
    internal WarWeaponController Weapons { get; private set; } = null!;
    private static readonly StringName Kernel = "native_kernel";
    private static readonly StringName Timeline = "timeline", WorkPose = "submit_work_pose",
        ValidateDepot = "_validate_depot", Land = "_present_entry", Loss = "_present_loss",
        Recall = "_finish_emergency_return", Authority = "is_authority",
        Explode = "explode", ExitTarget = "exit_target", ExitPose = "update_exit_visual",
        AttackClip = "attack_clip";

    public void bind_unit(CharacterBody2D body, Node drive, Node durability, Node abilities,
        Node arsenal, Node2D visual, GodotObject? terrain, double settle, double evasionDuration)
    {
        Body = body;
        _motor = drive.Get(Kernel).As<WarMotorKernel>();
        Weapons = arsenal.Get(Kernel).As<WarWeaponController>();
        _healthNode = durability;
        _actionNode = abilities;
        _displayNode = visual;
        Rig = visual.Get(Timeline).As<WarRigClock>();
        boarding = visual.Get(AttackClip).AsString() == "EnterPilot";
        _terrain = terrain;
        _settle = settle;
        _evasionDuration = evasionDuration;
    }

    // Replicated movement and weapons belong to the owner. Damage protection
    // still expires on the authority even when the next packet is late.
    public void advance_replica(double delta) => ApplyClock(Clock.Advance(sim_time, invulnerable, delta));

    private void ApplyClock(in Clock result)
    {
        sim_time = result.Time;
        invulnerable = result.Invulnerability;
    }

    private bool Transition(double delta, in ClockResult result)
    {
        switch (result.Kind)
        {
            case TransitionKind.Loss:
                death_age = result.Elapsed;
                double delay = Body.Call(Loss, delta).AsDouble();
                _motor.Brake(delta);
                if (!exploded && death_age >= delay) Body.Call(Explode);
                respawn_remaining = result.Remaining;
                if (!exploded) AdvanceClip(delta);
                return true;
            case TransitionKind.Entry:
                entry_remaining = result.Remaining;
                Body.Call(Land, result.Settled);
                if (entry_remaining == 0) invulnerable = 3;
                return true;
            case TransitionKind.Recall:
                emergency_return_remaining = result.Remaining;
                if (result.Remaining > 0) return false;
                var world = Body.GetParent();
                if (world.Get(Authority).AsBool()) world.Call(Recall, Body);
                return true;
            default: return false;
        }
    }

    // Keep component callbacks synchronous. Burn, skill activation, terrain
    // contact and firing can each replace a loadout or destroy the unit.
    public bool probe { get; set; }
    public long motor_usec { get; internal set; }
    public long weapon_usec { get; internal set; }

    public long abilities_usec { get; private set; }
    public long animation_usec { get; private set; }
    public bool viewer_locked { get; set; }
    public double cooldown { get; set; }
    public double reload_remaining { get; set; }
    public double heat { get; set; }
    public bool overheated { get; set; }
    public int burst_left { get; set; }
    public void publish_panel() => Weapons.PublishPanel(this);
    internal WarRigClock Rig { get; private set; } = null!;
    internal bool Hover => _motor.Hover;
    private long _physicsTick;

    private void AdvanceClip(double delta)
    {
        ulong mark = probe ? Time.GetTicksUsec() : 0;
        Rig.advance(this, delta, _physicsTick);
        if (probe) animation_usec += (long)(Time.GetTicksUsec() - mark);
    }

    // Editor previews and prediction join the exact same phases as a whole
    // battle. Their view never rebinds the live seat or its weapon bank.
    public void tick(double delta) =>
        WarBattleSimulation.RunOne(this, delta, (long)Engine.GetPhysicsFrames());

    // Produce once, before any scene callback. Ordering fences and short
    // batches share this pulse and only re-evaluate a changed input.
    internal static void ScheduleActions(WarBattleGrid grid, double dt)
    {
        var batch = grid.ActionBatch;
        var seats = grid.Seats;
        batch.Begin(seats.Length, dt);
        for (int row = 0; row < seats.Length; ++row)
        {
            var seat = seats[row];
            bool authority = seat.burn_remaining > 0 && seat.hp > 0 && seat.Body.GetParent().Get(Authority).AsBool();
            batch.Bind(row, seat._data, seat._row, seat._settle, seat._dpSpeed, seat._knockdownGrace, authority);
        }
        grid.Worker.Submit(batch.Compute);
    }

    internal static int Admit(WarBattleGrid grid, int[] work, int count, double dt, long tick)
    {
        var batch = grid.ActionBatch;
        var seats = grid.Seats;
        int next = 0;
        for (int k = 0; k < count; ++k)
        {
            int row = work[k];
            var state = seats[row];
            state._physicsTick = tick;
            if (state.awaiting_deployment) continue;
            if (state.emergency_return_remaining >= 0 && state.hp > 0 && state.entry_remaining <= 0)
                state.Body.Call(ValidateDepot);
            ++state.simulation_steps;
            // A previous landing, death, or supply callback can have replaced
            // this hull or cancelled recall. Only commit a matching plan.
            ref readonly var plan = ref batch.Rows[row];
            var live = ClockInput.Read(state._data, state._row, state._settle);
            var result = live == plan.Start ? plan.Clock : live.Evaluate(dt);
            state.ApplyClock(result.Now);
            state.flash = result.Flash;
            if (result.Kind != TransitionKind.None && state.Transition(dt, result)) continue;
            state.tackle_cooldown = result.Cooldown;
            state.tackle_remaining = result.Tackle;
            work[next++] = row;
        }
        return next;
    }

    internal static int Actions(WarBattleGrid grid, int[] work, int count, double dt)
    {
        int next = 0;
        var seats = grid.Seats;
        for (int k = 0; k < count; ++k)
        {
            int i = work[k];
            var state = seats[i];
            bool health = state.recovery_pending || state.field_active;
            ref readonly var plan = ref grid.ActionBatch.Rows[i];
            if (health) state.StepHealth(dt, plan);
            if (state.hp <= 0 || state.ActionOccupied(dt)) continue;
            ulong mark = state.probe ? Time.GetTicksUsec() : 0;
            var input = Command.Read(state._data, state._row, state.sim_time);
            state.PublishAbilities(dt, input == plan.Command ? plan.Ability : input.Evaluate(dt));
            if (state.probe) state.abilities_usec += (long)(Time.GetTicksUsec() - mark);
            // Inputs, terrain and skill callbacks may replace a hull in place.
            var body = state.Body;
            Vector2 start = body.Position;
            if (state.variable_terrain) state.Sample(start);
            if (state.hp <= 0) continue;
            grid.PositionRows[i] = start;
            grid.VelocityRows[i] = body.Velocity;
            grid.Motors[i] = state._motor;
            work[next++] = i;
        }
        return next;
    }

    private bool ActionOccupied(double delta)
    {
        if (exit_remaining > 0)
        {
            Vector2 target = Body.Get(ExitTarget).AsVector2();
            Body.Position = Body.Position.Lerp(target, (float)System.Math.Min(delta / exit_remaining, 1));
            exit_remaining = Decay(exit_remaining, delta);
            if (exit_remaining < 0.00001)
            {
                Body.Position = target;
                exit_remaining = 0;
            }
            Body.Call(ExitPose);
            AdvanceClip(delta);
            return true;
        }
        if (parked_by >= 0 || boarding)
        {
            Body.Velocity = Vector2.Zero;
            AdvanceClip(delta);
            return true;
        }
        if (clash.Count == 0) return false;
        if (skill_cooldown > 0) skill_cooldown = Decay(skill_cooldown, delta);
        StepSystem(delta, false);
        resolve_height(delta);
        return true;
    }

    internal static void Heights(WarBattleGrid grid, System.ReadOnlySpan<int> work, double delta)
    {
        for (int k = 0; k < work.Length; ++k)
        {
            int i = work[k];
            var state = grid.Seats[i];
            if (state.emergency_return_remaining >= 0)
                state.facing = state.recall_facing;
            state.ResolveHeight(delta, grid.PositionRows[i]);
        }
    }

    internal static void Animate(WarBattleGrid grid, System.ReadOnlySpan<int> work, double dt)
    {
        for (int k = 0; k < work.Length; ++k)
        {
            int i = work[k];
            var state = grid.Seats[i];
            var rig = state.Rig;
            rig.Motion(state._motor.FlushPose());
            if (state.facing != grid.MovementHeading[i] || state.evasion > 0)
                state._displayNode.Rotation = (float)(state.body_facing() + state.evasion_rotation(0));
            rig.shield_visible = state.shield_hp > 0;
            state.AdvanceClip(dt);
            if (state.presentation_active && (state.tool_motion >= 0 || rig.work_pose))
                state._displayNode.Call(WorkPose);
        }
    }
}
