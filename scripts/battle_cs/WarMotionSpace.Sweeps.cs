using Godot;
using System;

namespace ProjectWar.Battle;

public partial class WarMotionSpace
{
    internal readonly MotionCosts? Costs = Array.IndexOf(OS.GetCmdlineUserArgs(), "--profile-motion") >= 0
        ? new MotionCosts() : null;

    // Opt-in timings in milliseconds per fixed turn, not per visual frame.
    // Only the main thread touches counters. Include inactive broad-phase
    // ticks so dense-room retries do not hide the real physics cost.
    internal sealed class MotionCosts
    {
        internal long Snapshot, Sweeps, Input, Integration, Queries, Slide, Publish, Pose, SweepWait, DriveWait;
        internal long Steps, Clear, Contacts;
        private int _ticks;
        internal long Start() => System.Diagnostics.Stopwatch.GetTimestamp();

        internal long Record(ref long counter, long previous)
        {
            long now = Start();
            counter += now - previous;
            return now;
        }

        internal void Report(WarMotionSpace space)
        {
            if (++_ticks < 30) return;
            double scale = 1000.0 / System.Diagnostics.Stopwatch.Frequency / _ticks;
            GD.Print($"MOTOR_PROFILE n={space._count} steps={Steps} clear={Clear} physics={Contacts} " +
                $"rows={space._solvedRows} parallel={space._parallelRows} " +
                $"gaps={space._field.GapRejects} layers={space._field.LayerRejects} bounds={space._foldedBounds} " +
                $"frame_ms snapshot={Snapshot * scale:F3} sweeps={Sweeps * scale:F3} input={Input * scale:F3} " +
                $"integrate={Integration * scale:F3} queries={Queries * scale:F3} slide={Slide * scale:F3} " +
                $"publish={Publish * scale:F3} pose={Pose * scale:F3} " +
                $"sweep_wait={SweepWait * scale:F3} drive_wait={DriveWait * scale:F3}");
            _ticks = 0;
            Snapshot = Sweeps = Input = Integration = Queries = Slide = Publish = Pose = SweepWait = DriveWait = 0;
            Steps = Clear = Contacts = 0;
        }
    }
    private long _reused, _confirmed;
    public double[] sweep_work() => _field.Statistics();
    public long[] sweep_counts() => [_reused, _confirmed, _field.Accepted, _field.Outliers, _field.OnWorker];
}
