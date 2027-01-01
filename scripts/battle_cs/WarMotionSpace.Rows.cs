using Godot;
using System;
using System.Threading.Tasks;

namespace ProjectWar.Battle;

public partial class WarMotionSpace
{
    // Compact the live prefix only. Gaps in the roster are spectators,
    // wrecks, or units still in an action that owns locomotion.
    private WarMotorKernel.DriveRow[] _rowsBuffer = [];
    private Action? _solvePrefix;
    private int _prefixCount;
    private double _driveDelta;
    private long _solvedRows, _parallelRows;
    public long[] row_counts() => [_solvedRows, _parallelRows];

    private void SolvePrefix() => SolveRange(0, _prefixCount, _driveDelta);

    private void SolveRange(int start, int end, double delta)
    {
        for (int n = start; n < end; ++n)
            WarMotorKernel.SolveDrive(ref _rowsBuffer[n], delta, _delta);
    }

    private void SampleRange(WarBattleGrid grid, int[] indices, int start, int end)
    {
        var positions = grid.PositionRows;
        var velocities = grid.VelocityRows;
        var motors = grid.Motors;
        for (int n = start; n < end; ++n)
        {
            int i = indices[n];
            motors[i].SampleDrive(positions[i], velocities[i], out _rowsBuffer[n]);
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
        if (_rowsBuffer.Length < count)
            Array.Resize(ref _rowsBuffer, Math.Max(count, Math.Max(32, _rowsBuffer.Length * 2)));
        // Solve a sealed prefix during the remaining ordered input reads.
        // The worker has only DriveRows and immutable tables. It never
        // observes the live actor columns, command buffer or collision grid.
        // Short groups do not submit anything to the thread pool.
        Task? worker = null;
        int split = 0;
        if (count >= 512 && CanOverlap)
        {
            split = count * 2 / 3;
            SampleRange(grid, indices, 0, split);
            _prefixCount = split;
            _driveDelta = delta;
            worker = Task.Run(_solvePrefix ??= SolvePrefix);
            _parallelRows += split;
        }
        try
        {
            SampleRange(grid, indices, split, count);
            if (costs != null) stamp = costs.Record(ref costs.Input, stamp);
            SolveRange(split, count, delta);
        }
        finally
        {
            // No publication, callback or buffer reuse until all rows are
            // complete, even if collecting the tail throws.
            if (worker != null)
            {
                long wait = costs?.Start() ?? 0;
                worker.GetAwaiter().GetResult();
                if (costs != null) costs.Record(ref costs.DriveWait, wait);
            }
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
            if (ordered && n != start && _rowsBuffer[n].Ignited) break;
            int i = indices[n];
            var seat = seats[i];
            ref var row = ref _rowsBuffer[n];
            if (row.Start != positions[i] || row.Initial != velocities[i])
            {
                motors[i].SampleDrive(positions[i], velocities[i], out row);
                WarMotorKernel.SolveDrive(ref row, delta, _delta);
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
