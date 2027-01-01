using Godot;
using System;

namespace ProjectWar.Battle;

// Presentation only. The authority, peer and test field submit the same
// rig rows and atlas planes. No gameplay state is integrated here.
public partial class WarBattleSimulation
{
    // The view consumes completed time once, irrespective of the ratio of
    // physics to render frames. These counters belong to this battle only.
    // All scene and canvas work remains on the main thread.
    private double _unseenSeconds;
    public long published_steps { get; private set; }
    public long presented_steps { get; private set; }
    public long coalesced_steps { get; private set; }

    private void PublishView(double delta)
    {
        ++published_steps;
        _unseenSeconds += delta;
    }

    public double take_view_time()
    {
        if (published_steps == presented_steps) return 0;
        coalesced_steps += published_steps - presented_steps - 1;
        presented_steps = published_steps;
        double dt = _unseenSeconds;
        _unseenSeconds = 0;
        return dt;
    }

    // Capture the pre-move endpoint once for the entire batch. Visibility
    // gates local feedback, but never gates simulation or network interest.
    private static void LatchRoots(Node world, WarBattleGrid grid, Rect2 visible, bool render)
    {
        int presented = 0;
        var seats = grid.Seats;
        for (int i = 0; i < seats.Length; i++)
        {
            var seat = seats[i];
            var body = seat.Body;
            bool show = render && seat.fog_visibility > 0 && !seat.awaiting_deployment &&
                visible.HasPoint(grid.PositionRows[i]);
            if (show != seat.presentation_active) body.Set(Present, show);
            if (show != body.Visible) body.Visible = show;
            if (show && seat.hp > 0) ++presented;
            if (show && seat.draw_rig is { } rig) rig.RecordRoot(body, seat.Display);
        }
        world.Set(Presented, presented);
    }

    // Diagnostics read a copy on request only. The normal path consumes the
    // schedule and submits all planes without marshalling a per-seat array.
    public long poses_visited { get; private set; }
    public long poses_drawn { get; private set; }
    public int[] view_strides => _strides;
    // One packed result indexed by the same roster as spatial.actors. Zero
    // means off screen. Positive values are bone sample intervals in ticks.
    private int[] _strides = [];
    private long _viewTick = -1;
    // Only pose evaluation is budgeted. Keep hysteresis so a camera near
    // the threshold doesn't alternate tiers on every frame.
    private double _poseCostUsec;
    private bool _busyPoses;
    public long budget_frames { get; private set; }

    // Between physics ticks the renderer often draws an interpolated
    // frame. Lend that frame a subset of distant poses, never a gameplay
    // event or a second update of the combat clock. Indices expire each tick.
    private int[] _waiting = [];
    private int _waitCount;
    private long _posePhase;
    private double _spareCost;
    private bool _intermediate;
    public long spare_poses { get; private set; }

    internal void QueuePose(int row) => _waiting[_waitCount++] = row;

    private void Interpolate(WarBattleGrid grid, WarUnitBatch batch, WarSensorBatch? sensors)
    {
        _intermediate = true;
        if (_waitCount > 0)
        {
            ulong start = Time.GetTicksUsec();
            for (int j = 0; j < _waitCount; ++j)
            {
                int row = _waiting[j];
                var seat = grid.Seats[row];
                if (!seat.presentation_active || !seat.Rig.SubmitRow(seat, _viewTick, _posePhase,
                    _strides[row], true, batch, row)) continue;
                ++spare_poses;
                ++poses_drawn;
            }
            _spareCost = Time.GetTicksUsec() - start;
            _waitCount = 0;
        }
        using (grid.Sections?.Measure("layers"))
        {
            if (!batch.CanInterpolate(grid)) batch.submit(grid, sensors);
            else if (batch.Blending) batch.Present(sensors);
        }
    }

    public void submit_view(WarBattleGrid grid, Camera2D? camera, Node2D? viewer,
        Node2D? player, int viewerTeam, int count, int hz, byte[] bands, bool debug, long tick, long phase,
        WarUnitBatch? batch, WarSensorBatch? sensors, bool fixedView, bool spreadDraw)
    {
        using var timing = grid.Sections?.Measure("view_total");
        var seats = grid.Seats;
        bool draw = tick >= 0;
        // Remote interpolation can change the body between physics ticks.
        // Only an authoritative, running battle may reuse a complete snapshot.
        if (fixedView && draw && tick == _viewTick && batch != null && batch.CanInterpolate(grid))
        {
            Interpolate(grid, batch, sensors);
            return;
        }
        bool lend = fixedView && draw && _intermediate && tick == _viewTick + 1 &&
            batch is { Blending: true } && batch.CanInterpolate(grid);
        _intermediate = false;
        _waitCount = 0;
        _posePhase = phase;
        _viewTick = fixedView && draw ? tick : -1;
        if (_strides.Length != seats.Length)
        {
            _strides = new int[seats.Length];
            _waiting = new int[seats.Length];
        }
        Vector2 eye = camera?.Position ?? default;
        Vector2 center = eye + (camera?.Offset ?? default);
        double zoom = camera?.Zoom.X ?? 1;
        bool budgeted = draw && count >= 80 && camera != null;
        ulong started = budgeted ? Time.GetTicksUsec() : 0;
        if (budgeted && _busyPoses) ++budget_frames;
        for (int i = 0; i < seats.Length; i++)
        {
            var seat = seats[i];
            if (!seat.presentation_active)
            {
                _strides[i] = 0;
                continue;
            }
            seat.present_plate(viewerTeam, debug);
            bool focused = seat.viewer_locked || camera == null || seat.Body == viewer || seat.Body == player;
            bool distant = i < bands.Length && bands[i] == 2 && seat.actor_id == i;
            int stride = seat.display_stride(eye, center, zoom, count, hz, focused, distant, budgeted && _busyPoses);
            _strides[i] = stride;
            if (!draw) continue;
            // The 47px blade is only ~14px in this overview. Use the authored
            // extended frame for background AI, with hysteresis at both edges.
            var rig = seat.Rig;
            bool overview = rig.compact_blades ? count >= 80 && zoom < 0.35 : count >= 96 && zoom <= 0.30;
            rig.SetBladeDetail(seat, overview && batch != null && seat.adaptive_poses &&
                !focused && !seat.is_player && seat.owner_peer == 0 && seat.clash.Count == 0);
            poses_visited++;
            // Interpolate every root on the physics draw. Publish the distant
            // pose with its trails on the very next draw at the same clock.
            // Player/target, network players and non-adaptive rigs stay live.
            if (lend && spreadDraw && !focused && seat.adaptive_poses && !seat.is_player &&
                seat.owner_peer == 0 && stride > 1)
            {
                QueuePose(i);
                continue;
            }
            // A spare frame may paint a continuing animation. Player input,
            // nearby actions, changed equipment and contacts stay immediate.
            bool defer = lend && stride > 1 && seat.adaptive_poses && seat.owner_peer == 0 &&
                !focused && (distant || stride >= 3) && !seat.is_player;
            if (seat.Rig.SubmitRow(seat, tick, phase, stride, count >= 48, batch, i, defer ? this : null)) poses_drawn++;
        }
        if (budgeted)
        {
            _poseCostUsec += (Math.Min(8000d, Time.GetTicksUsec() - started + _spareCost) - _poseCostUsec) / 24;
            if (_poseCostUsec > 1600) _busyPoses = true;
            else if (_poseCostUsec < 850) _busyPoses = false;
        }
        else if (draw) { _poseCostUsec = 0; _busyPoses = false; }
        _spareCost = 0;
        if (draw && batch != null)
        {
            batch.UseSheets = zoom < 0.55 && count >= 48;
            using (grid.Sections?.Measure("layers"))
                batch.submit(grid, sensors);
        }
    }
}
