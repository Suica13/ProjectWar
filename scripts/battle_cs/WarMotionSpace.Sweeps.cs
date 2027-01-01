using Godot;
using System;
using System.Threading.Tasks;

namespace ProjectWar.Battle;

public partial class WarMotionSpace
{
    // The previous velocity only predicts an envelope, never game physics.
    // A unit outside its envelope takes the ordinary exact sweep. Its actual
    // landing immediately invalidates all proofs that could touch it.
    private const float MaxTravel = 12f;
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
                $"gaps={space._gapRejects} layers={space._layerRejects} bounds={space._foldedBounds} " +
                $"frame_ms snapshot={Snapshot * scale:F3} sweeps={Sweeps * scale:F3} input={Input * scale:F3} " +
                $"integrate={Integration * scale:F3} queries={Queries * scale:F3} slide={Slide * scale:F3} " +
                $"publish={Publish * scale:F3} pose={Pose * scale:F3} " +
                $"sweep_wait={SweepWait * scale:F3} drive_wait={DriveWait * scale:F3}");
            _ticks = 0;
            Snapshot = Sweeps = Input = Integration = Queries = Slide = Publish = Pose = SweepWait = DriveWait = 0;
            Steps = Clear = Contacts = 0;
        }
    }
    private enum Sweep : byte { Uncertain, Clear }
    private struct Motion
    {
        internal Vector2 End, Velocity;
        internal ulong Frame;
        internal int Cell;
        internal float Travel;
        internal bool Finished;
    }

    private Motion[] _motion = [];
    private Sweep[] _proof = [];
    private ulong[] _invalid = [];
    private bool _planned;
    private ulong _frame, _generation;
    private long _reused, _confirmed, _accepted, _outliers, _parallel;
    private static readonly bool CanOverlap = System.Environment.ProcessorCount >= 4;
    private Action? _proofWorker;
    private Task? _proofPending;

    public long[] sweep_counts() => [_reused, _confirmed, _accepted, _outliers, _parallel];

    private void PrepareSweeps()
    {
        _planned = _count >= 64;
        if (!_planned) return;
        // The immutable index now overlaps weapon preparation, status
        // updates and motor input capture. No physics or node access here.
        // A single pool job avoids a fork/join inside BeginRoster.
        if (_count >= 768 && CanOverlap)
        {
            _parallel++;
            _proofPending = Task.Run(_proofWorker ??= PrepareProofs);
        }
        else PrepareProofs();
    }

    // The scene thread owns this fence. The first reader or writer of
    // sweep data joins once, including non-motor teleports and early exits.
    private void JoinProofs()
    {
        var pending = _proofPending;
        if (pending == null) return;
        long start = Costs?.Start() ?? 0;
        try { pending.GetAwaiter().GetResult(); }
        finally
        {
            _proofPending = null;
            if (Costs != null) Costs.Record(ref Costs.SweepWait, start);
        }
    }

    private void PrepareProofs()
    {
        for (int i = 0; i < _count; ++i)
        {
            Vector2 p = _circles[i].Center;
            _motion[i].Cell = Math.Clamp((int)(p.Y / Cell), 0, _rows - 1) * _columns +
                              Math.Clamp((int)(p.X / Cell), 0, _columns - 1);
            _proof[i] = Probe(i, p);
        }
    }

    private Sweep Probe(int id, Vector2 p)
    {
        float radius = _circles[id].Radius + Margin;
        float expanded = radius + _motion[id].Travel + 0.125f;
        float left = p.X - expanded, right = p.X + expanded;
        float top = p.Y - expanded, bottom = p.Y + expanded;
        if (!(left >= 0 && top >= 0 && right < _width * _tile && bottom < _height * _tile) ||
            (_hasTerrain && TerrainOverlap(left, right, top, bottom, expanded))) return Sweep.Uncertain;
        float reach = expanded + _largest + MaxTravel;
        int x0 = Math.Max(0, (int)((p.X - reach) / Cell));
        int x1 = Math.Min(_columns - 1, (int)((p.X + reach) / Cell));
        int y0 = Math.Max(0, (int)((p.Y - reach) / Cell));
        int y1 = Math.Min(_rows - 1, (int)((p.Y + reach) / Cell));
        for (int y = y0; y <= y1; ++y)
        for (int x = x0; x <= x1; ++x)
        for (int j = _heads[y * _columns + x]; j >= 0; j = _circles[j].Next)
        {
            if (j == id) continue;
            ref readonly var other = ref _circles[j];
            float gap = expanded + other.Radius + _motion[j].Travel;
            if (p.DistanceSquaredTo(other.Center) <= gap * gap) return Sweep.Uncertain;
        }
        return Sweep.Clear;
    }

    private void InvalidateArrival(Vector2 p, float radius)
    {
        ++_outliers;
        float reach = radius + _largest + MaxTravel + Margin + 0.125f;
        int x0 = Math.Max(0, (int)((p.X - reach) / Cell));
        int x1 = Math.Min(_columns - 1, (int)((p.X + reach) / Cell));
        int y0 = Math.Max(0, (int)((p.Y - reach) / Cell));
        int y1 = Math.Min(_rows - 1, (int)((p.Y + reach) / Cell));
        for (int y = y0; y <= y1; ++y)
        for (int x = x0; x <= x1; ++x)
            _invalid[y * _columns + x] = _generation;
    }
}
