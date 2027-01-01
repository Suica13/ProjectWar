using System;
using Godot;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

/// <summary>
/// One scheduler for host, offline battle and the locally predicted seat.
/// Commands can swap pilots and ownership. Resolve the owner *after* input,
/// then commit the move before the next seat's queries, even on a large map.
/// </summary>
public partial class WarBattleSimulation : RefCounted
{
    private static readonly StringName Think = "_think_roster", Apply = "_apply_command",
        Prepare = "_prepare_scene_input", Present = "presentation_active",
        Remote = "step_remote", Redeploy = "_try_redeploy",
        Presented = "presented_count";
    internal BattleSurface? Surface;
    private static readonly StringName PresentSurface = "_present_surface";

    public void present_environment(WarBattleGrid grid, Node2D viewer)
    {
        foreach (var seat in grid.Seats)
            if (seat.presentation_active && seat.NeedsSurface)
                seat.Body.Call(PresentSurface, viewer);
    }

    private int[] _decisionIds = [];
    private long _nextDecision;
    private double _decisionCredit;
    public long committed_moves { get; private set; }

    private static readonly StringName Reinforce = "_step_reinforcements", PrepareAI = "_prepare_decisions",
        FinishAI = "finish_decisions", Frame = "_prepare_view", Follow = "_after_moves",
        Step = "step", Objectives = "_step_objectives",
        Finish = "finish_match", Retire = "_retire_effects", Operation = "operation",
        Motion = "motion_space", Strategic = "strategic";
    public double elapsed { get; set; }
    public double remaining { get; set; } = 300;
    public double objective_clock { get; set; }

    // This is the whole authority tick, including the ordering between
    // movement, melee, projectiles and objectives. The scene supplies map,
    // equipment, networking and rendering services.
    public long advance(Node world, double delta, RefCounted spatial, WarBattleGrid grid,
        GDictionary commands, GodotObject? owners, GodotObject? sector, GodotObject melee,
        GodotObject projectiles, GDictionary jobs, int decisionLimit, bool render, GDictionary profile)
    {
        ulong start = Time.GetTicksUsec();
        elapsed += delta;
        using (grid.Sections?.Measure("reinforcements"))
            world.Call(Reinforce);
        remaining = Math.Max(0, remaining - delta);
        bool enabled;
        using (grid.Sections?.Measure("index_prepare"))
            enabled = world.Call(PrepareAI).AsBool();
        using (grid.Sections?.Measure("decisions"))
            Decide(world, grid, decisionLimit, enabled);
        using (grid.Sections?.Measure("index_finish"))
            spatial.Call(FinishAI);
        ulong mark = Stamp(profile, "ai", start);

        // Latch the last complete root transforms before any actor moves.
        using (grid.Sections?.Measure("view_latch"))
            LatchRoots(world, grid, world.Call(Frame).AsRect2(), render);
        AdvanceRoster(world, grid, world.Get(Motion).As<WarMotionSpace>(), delta,
            commands, owners, sector, jobs);
        world.Call(Follow);
        mark = Stamp(profile, "actors", mark);

        using (grid.Sections?.Measure("melee"))
            melee.Call(Step, delta);
        using (grid.Sections?.Measure("flight"))
            projectiles.Call(Step, delta);
        using (grid.Sections?.Measure("strategic"))
            world.Get(Strategic).AsGodotObject()?.Call(Step, delta);
        mark = Stamp(profile, "projectiles", mark);
        objective_clock += delta;
        if (objective_clock >= 0.1)
        {
            world.Call(Objectives, objective_clock);
            objective_clock = 0;
        }
        Stamp(profile, "objectives", mark);
        world.Call(Retire, delta);
        if (render) PublishView(delta);
        if (remaining <= 0 && world.Get(Operation).AsGodotObject() == null) world.Call(Finish);
        return (long)(Time.GetTicksUsec() - start);
    }

    private static ulong Stamp(GDictionary totals, string key, ulong from)
    {
        ulong now = Time.GetTicksUsec();
        totals[key] = totals[key].AsInt64() + (long)(now - from);
        return now;
    }

    private void Decide(Node world, WarBattleGrid grid, int limit, bool enabled)
    {
        int n = grid.Seats.Length;
        if (n == 0) return;
        _decisionCredit += Math.Min(limit, (n + 3) / 4) * 0.8;
        int count = (int)_decisionCredit;
        _decisionCredit -= count;
        if (_decisionIds.Length < count) _decisionIds = new int[count];
        int ready = 0;
        var data = grid.StateColumns;
        for (int i = 0; i < count; ++i)
        {
            int index = (int)(_nextDecision++ % n);
            if (enabled && !data.is_player[index] && data.owner_peer[index] == 0 && data.hp[index] > 0
                && data.Other[index].parked_by < 0)
                _decisionIds[ready++] = index;
        }
        if (ready != 0) world.Call(Think, _decisionIds, ready);
    }

    // Sectors advance after the roster tick. The host and the predicted
    // seat read the same attack-relative limits, once per simulation step.
    internal readonly struct FrontLimits
    {
        private static readonly StringName Attacker = "attacker", Retreat = "retreat_until",
            Boundaries = "boundaries", Stage = "stage", Width = "width";
        private readonly bool _active, _retreat;
        private readonly int _attacker;
        private readonly double _origin, _advance, _defend;

        internal FrontLimits(GodotObject? front)
        {
            if (front == null) return;
            _active = true;
            _attacker = front.Get(Attacker).AsInt32();
            _origin = front.Get(Width).AsDouble();
            _retreat = front.Get(Retreat).AsDouble() > 0;
            int index = front.Get(Stage).AsInt32();
            using var bounds = front.Get(Boundaries).AsGodotArray();
            _defend = bounds[index].AsDouble();
            _advance = _retreat ? _defend : bounds[index + 1].AsDouble();
        }

        internal bool Active => _active;
        private double Depth(double x) => _attacker == 0 ? x : _origin - x;

        internal bool Outside(WarUnitState seat, float x) =>
            _active && !seat.awaiting_deployment && seat.hp > 0 && seat.parked_by < 0 &&
            (seat.team == _attacker ? Depth(x) > _advance : !_retreat && Depth(x) < _defend);

        internal void Constrain(WarUnitState seat)
        {
            if (!_active) return;
            var pos = seat.Body.Position;
            if (!Outside(seat, pos.X)) return;
            pos.X = (float)Depth(seat.team == _attacker ? _advance : _defend);
            seat.Body.Position = pos;
        }
    }
}
