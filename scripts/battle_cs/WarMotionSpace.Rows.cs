using Godot;
using System;

namespace ProjectWar.Battle;

public partial class WarMotionSpace
{
    // Compact the live prefix only. Gaps in the roster are spectators,
    // wrecks, or units still in an action that owns locomotion.
    private readonly MotorFrame _drive, _roster;
    private bool _predicted;
    public WarMotionSpace()
    {
        _drive = new MotorFrame(_field);
        _roster = new MotorFrame(_field);
    }

    private long _solvedRows, _parallelRows, _changed;
    public long[] row_counts() => [_solvedRows, _parallelRows, _changed];

    // Movement has no inter-seat reads until collision. Predict all drives at
    // once, before ordered events split the roster into short commit ranges.
    // Do not run collision or receive scene callbacks on the simulation thread.
    internal void ScheduleRoster(WarBattleGrid grid, double dt)
    {
        var seats = grid.Seats;
        _roster.Reserve(seats.Length, dt, _delta);
        for (int i = 0; i < seats.Length; ++i)
        {
            var unit = seats[i];
            ref var input = ref _roster.Inputs[i];
            if (unit.hp <= 0 || unit.awaiting_deployment || unit.entry_remaining > 0 ||
                unit.parked_by >= 0 || unit.exit_remaining > 0 || unit.emergency_return_remaining >= 0)
                input = default;
            else unit.Motor.SampleDrive(grid.PositionRows[i], grid.VelocityRows[i], out input);
            _roster.Rows[i] = input;
        }
        _predicted = true;
        grid.Worker.Submit(_roster.Integrate);
    }

    private void SampleRange(WarBattleGrid grid, int[] indices, int start, int end)
    {
        var positions = grid.PositionRows;
        var velocities = grid.VelocityRows;
        var motors = grid.Motors;
        for (int n = start; n < end; ++n)
        {
            int i = indices[n];
            motors[i].SampleDrive(positions[i], velocities[i], out _drive.Rows[n]);
        }
    }

    internal void SolveRows(WarBattleGrid grid, int[] indices, int count, double delta)
    {
        if (count <= 0) return;
        var seats = grid.Seats;
        var costs = Costs;
        long stamp = costs?.Start() ?? 0;
        bool probe = seats[indices[0]].probe;
        ulong started = probe ? Time.GetTicksUsec() : 0;
        _drive.Begin(count, delta, _delta);
        SampleRange(grid, indices, 0, count);
        if (costs != null) stamp = costs.Record(ref costs.Input, stamp);

        if (_predicted)
        {
            // Record equality includes immutable tuning identity and every
            // sampled control, status and timer. Never trust a partial key.
            for (int n = 0; n < count; ++n)
            {
                int slot = indices[n];
                ref var live = ref _drive.Rows[n];
                if (live.Equals(_roster.Inputs[slot]))
                {
                    live = _roster.Rows[slot];
                    if (grid.Worker.Active) ++_parallelRows;
                }
                else
                {
                    ++_changed;
                    MotorFrame.SolveDrive(ref live, delta, _delta);
                }
            }
        }
        else
        {
            grid.Worker.Run(_drive.Integrate);
            if (grid.Worker.Active) _parallelRows += count;
        }
        _solvedRows += count;
        if (costs != null) costs.Record(ref costs.Integration, stamp);

        if (probe) seats[indices[0]].motor_usec += (long)(Time.GetTicksUsec() - started);
    }

    // Ignition observes the pre-move pose. An out-of-sector landing has
    // to fire from its actual position, then be clamped before another
    // actor can collide with it. Neither case splits the numeric solve.
    internal int PublishRange(WarBattleGrid grid, int[] indices, int start, int count,
        double delta, in WarBattleSimulation.FrontLimits front, bool ordered, out bool correct)
    {
        correct = false;
        var positions = grid.PositionRows;
        var velocities = grid.VelocityRows;
        var motors = grid.Motors;
        var seats = grid.Seats;
        var costs = Costs;
        bool probe = seats[indices[start]].probe;
        ulong started = probe ? Time.GetTicksUsec() : 0;
        int n = start;
        while (n < count)
        {
            if (ordered && n != start && _drive.Rows[n].Ignited) break;
            int i = indices[n];
            var seat = seats[i];
            ref var row = ref _drive.Rows[n];
            if (row.Start != positions[i] || row.Initial != velocities[i])
            {
                motors[i].SampleDrive(positions[i], velocities[i], out row);
                MotorFrame.SolveDrive(ref row, delta, _delta);
            }
            motors[i].ApplyDrive(ref row, delta, costs, ordered);
            Vector2 end = seat.AdjustGround(row.Start, row.End);
            velocities[i] = end == row.End ? row.Velocity : seat.Body.Velocity;
            Committed(i, seat.Body, end);
            if (grid.Isolated) positions[i] = end;
            else grid.relocate(i, end);
            if (_audit && (end != seat.Body.Position || velocities[i] != seat.Body.Velocity))
            {
                if (++_differences <= 4) GD.PushError($"Motion row disagrees with body {i}");
            }
            ++n;
            if (front.Outside(seat, end.X)) { correct = true; break; }
        }
        if (probe) seats[indices[start]].motor_usec += (long)(Time.GetTicksUsec() - started);
        return n;
    }

    // Isolated motion tests may submit a subset without running the action
    // system. Sample the scene at this boundary and publish poses immediately.
    public void move_roster(WarBattleGrid grid, int[] indices, double delta)
    {
        foreach (int i in indices)
        {
            var body = grid.Seats[i].Body;
            grid.PositionRows[i] = body.Position;
            grid.VelocityRows[i] = body.Velocity;
        }
        if (indices.Length == 0) return;
        SolveRows(grid, indices, indices.Length, delta);
        PublishRange(grid, indices, 0, indices.Length, delta, default, false, out _);
        foreach (int i in indices) grid.Seats[i].Rig.Motion(grid.Motors[i].FlushPose());
    }
}
