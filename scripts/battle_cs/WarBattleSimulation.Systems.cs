using System;
using Godot;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarBattleSimulation
{
    // Each entry represents an index in the battlefield, never a cloned
    // combatant. A phase can remove a row by compacting this prefix in place.
    private int[] _work = [];
    public long system_batches { get; private set; }
    public long moving_rows { get; private set; }
    public long grouped_rows { get; private set; }
    public int largest_batch { get; private set; }

    private static int Systems(WarBattleGrid grid, int[] rows, int count, WarMotionSpace? space, double dt, long tick, FrontLimits front = default)
    {
        using (grid.Sections?.Measure("admit"))
            count = WarUnitState.Admit(grid, rows, count, dt, tick);
        using (grid.Sections?.Measure("actions"))
            count = WarUnitState.Actions(grid, rows, count, dt);
        if (count == 0) return 0;
        if (space != null)
        {
            using (grid.Sections?.Measure("move_solve"))
                space.SolveRows(grid, rows, count, dt);
            int start = 0;
            while (start < count)
            {
                int end;
                bool correct;
                using (grid.Sections?.Measure("move_commit"))
                    end = space.PublishRange(grid, rows, start, count, dt, front, true, out correct);
                ResolveRange(grid, rows.AsSpan(start, end - start), dt);
                if (correct)
                {
                    int i = rows[end - 1];
                    var seat = grid.Seats[i];
                    front.Constrain(seat);
                    Vector2 position = seat.Body.Position;
                    space.Committed(i, seat.Body, position);
                    grid.relocate(i, position);
                }
                start = end;
            }
        }
        else
        {
            // Editor and client prediction have no authoritative motion space.
            // The motor's one-row entry uses the same integration kernel.
            for (int k = 0; k < count; ++k)
            {
                int i = rows[k];
                var seat = grid.Seats[i];
                Vector2 start = grid.PositionRows[i];
                Vector2 end = seat.AdjustGround(start, grid.Motors[i].Step(dt, start));
                grid.PositionRows[i] = end;
                grid.VelocityRows[i] = seat.Body.Velocity;
                if (!grid.Isolated) grid.relocate(i, end);
            }
            ResolveRange(grid, rows.AsSpan(0, count), dt);
            if (front.Active)
                for (int k = 0; k < count; ++k)
                {
                    int i = rows[k];
                    var seat = grid.Seats[i];
                    front.Constrain(seat);
                    grid.relocate(i, seat.Body.Position);
                }
        }
        return count;
    }

    private static void ResolveRange(WarBattleGrid grid, ReadOnlySpan<int> rows, double dt)
    {
        foreach (int i in rows) grid.MovementHeading[i] = grid.Seats[i].facing;
        using (grid.Sections?.Measure("heights"))
            WarUnitState.Heights(grid, rows, dt);
        using (grid.Sections?.Measure("fire_rows"))
            WarWeaponController.FireRows(grid, rows, dt);
        using (grid.Sections?.Measure("animation"))
            WarUnitState.Animate(grid, rows, dt);
    }

    // A view must not keep an abandoned actor, scene or room alive. Nested
    // preview calls get their own temporary view rather than mutating the
    // active callback's work list.
    [ThreadStatic] private static WarBattleGrid? _preview;
    internal static void RunOne(WarUnitState seat, double dt, long tick)
    {
        var single = _preview ?? WarBattleGrid.Preview();
        _preview = null;
        single.Seats[0] = seat;
        single.Units[0] = seat.Body;
        single.Motors[0] = seat.Motor;
        try
        {
            WarUnitState.ScheduleActions(single, dt);
            single.Worker.Join();
            Systems(single, single.SingleWork, 1, null, dt, tick);
        }
        finally
        {
            single.Seats[0] = null!;
            single.Units[0] = null!;
            single.Motors[0] = null!;
            _preview = single;
        }
    }

    private void ApplyInput(Node world, WarUnitState seat, GDictionary commands, GDictionary idle)
    {
        int id = seat.actor_id;
        if (!commands.TryGetValue(id, out var input)) return;
        using (input)
        using (var command = input.AsGodotDictionary()) dispatch(world, seat, command, idle);
        commands.Remove(id);
    }

    public void predict(Node world, WarUnitState seat, double delta, GDictionary commands, GodotObject? sector)
    {
        if (seat.hp <= 0) return;
        using var idle = world.Get(Idle).AsGodotDictionary();
        ApplyInput(world, seat, commands, idle);
        if (seat.carrying || seat.Weapons.HoldingTool || seat.tool_motion >= 0)
            PrepareOwner(world, seat, delta, null, false, true);
        RunOne(seat, delta, (long)Engine.GetPhysicsFrames());
        new FrontLimits(sector).Constrain(seat);
    }

    private void Drain(WarBattleGrid grid, WarMotionSpace? space, int count, double dt, long tick, in FrontLimits front)
    {
        if (count == 0) return;
        int moved = Systems(grid, _work, count, space, dt, tick, front);
        ++system_batches;
        moving_rows += moved;
        if (moved > 1) grouped_rows += moved;
        largest_batch = Math.Max(largest_batch, moved);
        committed_moves += moved;
    }

    // End the current group before executing a command that can synchronously
    // transfer authority, move another unit, inflict damage or alter terrain.
    // This keeps melee, deployment, support objects and network actions in
    // roster order without turning ordinary movement and shots into callbacks.
    private void AdvanceRoster(Node world, WarBattleGrid grid, WarMotionSpace? space, double dt,
        GDictionary commands, GodotObject? owners, GodotObject? sector, GDictionary jobs, Rect2 visible, bool render)
    {
        long tick = (long)Engine.GetPhysicsFrames();
        int count = 0;
        var front = new FrontLimits(sector);
        var seats = grid.Seats;
        if (_work.Length < seats.Length) _work = new int[seats.Length];
        using var idle = world.Get(Idle).AsGodotDictionary();
        bool hasCommands = commands.Count != 0, hasJobs = jobs.Count != 0;
        using (grid.Sections?.Measure("move_prepare"))
            space?.BeginRoster(grid);
        try
        {
            WarUnitState.ScheduleActions(grid, dt);
            try
            {
                using (grid.Sections?.Measure("view_latch"))
                    LatchRoots(world, grid, visible, render);
            }
            finally { grid.Worker.Join(); }
            using (grid.Sections?.Measure("move_prepare"))
                space?.ScheduleRoster(grid, dt);
            try
            {
                using (grid.Sections?.Measure("weapon_prepare"))
                    grid.PrepareWeapons(dt);
            }
            finally { grid.Worker.Join(); }
            for (int i = 0; i < seats.Length; i++)
            {
                var seat = seats[i];
                seat.path_refresh = Math.Max(0, seat.path_refresh - dt);
                var body = seat.Body;
                bool job = hasJobs && jobs.ContainsKey(seat.actor_id);
                bool barrier = job || seat.owner_peer > 0 || seat.is_player ||
                    seat.awaiting_deployment || seat.hp <= 0 || seat.entry_remaining > 0 ||
                    seat.emergency_return_remaining >= 0 || seat.exit_remaining > 0 ||
                    seat.parked_by >= 0 || seat.boarding || seat.clash.Count != 0 ||
                    seat.burn_remaining > 0 || seat.detonation_remaining >= 0 ||
                    seat.tool_motion >= 0 || seat.Rig.attack_clip == "EnterPilot";
                bool command = hasCommands && (barrier ? commands.ContainsKey(seat.actor_id) :
                    NeedsScene(world, seat, commands, idle));
                barrier |= command || seat.Weapons.RequiresOrderedTurn ||
                    seat.order_transform || seat.order_system || seat.order_boost_system;

                if (!barrier)
                {
                    _work[count++] = i;
                    continue;
                }
                Drain(grid, space, count, dt, tick, front);
                count = 0;
                if (command) ApplyInput(world, seat, commands, idle);
                bool external = owners != null && seat.owner_peer > 0;
                bool scene = external || seat.Weapons.HoldingTool || seat.tool_motion >= 0 || job;
                bool remote = scene && PrepareOwner(world, seat, dt, owners, job, false);
                bool moved = false;
                if (remote && owners != null && !seat.awaiting_deployment && seat.hp > 0 &&
                    seat.entry_remaining <= 0 && seat.emergency_return_remaining < 0)
                    owners.Call(Remote, body, dt);
                else
                {
                    _work[0] = i;
                    moved = Systems(grid, _work, 1, space, dt, tick) != 0;
                    ++system_batches;
                    if (moved) ++moving_rows;
                }
                hasCommands = commands.Count != 0;
                hasJobs = jobs.Count != 0;
                front.Constrain(seat);
                if (!seat.is_player && seat.hp <= 0 && seat.respawn_remaining <= 0)
                    RedeploySeat(world, seat, sector);
                if (seat.exploded) continue;
                Vector2 position = body.Position;
                if (!moved || grid.PositionRows[i] != position)
                {
                    space?.Committed(i, body, position);
                    grid.relocate(i, position);
                    grid.VelocityRows[i] = body.Velocity;
                }
                ++committed_moves;
            }
            Drain(grid, space, count, dt, tick, front);
        }
        finally
        {
            grid.EndWeapons();
            space?.end_step();
        }
    }
}
