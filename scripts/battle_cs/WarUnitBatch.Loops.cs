using Godot;
using System;
using System.Collections.Generic;
using GArray = Godot.Collections.Array;

namespace ProjectWar.Battle;

// An authored loop is common to every unit with these bones, including
// differently painted units. The sampler owns the frames. Keep the table on
// the battle, never on a static cache of scenes or sprites.
public partial class WarUnitBatch
{
    private readonly Dictionary<(long, int, bool), Track> _tracks = new();
    internal sealed class Track(double duration, GArray frames)
    {
        internal readonly record struct Cell(RefCounted Pose, long Key, double[] Values);
        private static readonly StringName Values = "values";
        private readonly Cell?[] _cells = new Cell?[120];

        internal Cell? Lookup(double clock, bool repeat)
        {
            int index = duration <= 0 ? 0 : (int)Math.Round((repeat ? clock % duration : Math.Min(clock, duration)) * 60, MidpointRounding.AwayFromZero);
            if ((uint)index >= (uint)_cells.Length) return null;
            if (_cells[index] is { } hit) return hit;
            if (index >= frames.Count) return null;
            using var sample = frames[index];
            if (sample.AsGodotObject() is not RefCounted frame) return null;
            using var packed = frame.Get(Values);
            return _cells[index] = new(frame, (long)frame.GetInstanceId(), packed.AsFloat64Array());
        }
    }

    internal Track Loop(long skeleton, int clip, bool legacy, double duration, GArray frames)
    {
        var id = (skeleton, clip, legacy);
        if (_tracks.TryGetValue(id, out var track)) return track;
        if (_tracks.Count >= 192) _tracks.Clear();
        return _tracks[id] = new(duration, frames);
    }

    // Publish the sampled frames once. The GDScript socket/propulsion readers
    // see the very same PoseFrame as the renderer, even after several skipped
    // draw intervals. Never advance a clip in this pass.
    private readonly GArray _submitted = new();
    internal readonly bool UseLoops = !Array.Exists(OS.GetCmdlineUserArgs(), arg => arg == "--audit-loop-sampling");
    public long streamed_frames { get; private set; }
    public GArray pose_publications() => _submitted;
    internal void PublishFrame(int row, RefCounted frame)
    {
        _submitted.Add(row);
        _submitted.Add(frame);
        ++streamed_frames;
    }
}

public partial class WarLayerBatch
{
    private WarUnitBatch.Track? _loop;
    private int _poseFlags, _slot, _actionKind, _combo;
    private string _actionClip = "";
    private bool _reverseClip, _backwards;
    private long _loopBinding;
    private static int LoopFlags(WarUnitState s, WarRigClock c, int pose) =>
        pose | (c.shield_visible ? 8 : 0) | (c.boosting ? 16 : 0) | (s.submerged ? 32 : 0) |
        (s.in_space ? 64 : 0) | (s.elevation <= (s.Hover ? 8 : 1.1) ? 128 : 0);

    // Called on a normal sampled draw. A new layer list, aim pose, hand,
    // terrain state or special action must go through normal binding first.
    public void bind_loop(WarUnitState seat, int flags, long skeleton, int clip, bool legacy,
        double duration, GArray frames, bool reverse)
    {
        if (!_distant || _renderer is not { UseLoops: true } batch) return;
        _slot = seat.Rig.weapon_slot;
        _loopBinding = BindingVersion;
        _loop = batch.Loop(skeleton, clip, legacy, duration, frames);
        _actionKind = flags is WarRigClock.Swing or WarRigClock.Stagger ? flags : 0;
        _actionClip = _actionKind == WarRigClock.Stagger ? seat.Rig.state_clip : seat.Rig.attack_clip;
        _combo = seat.Weapons.combo;
        _poseFlags = LoopFlags(seat, seat.Rig, _actionKind == 0 ? flags : seat.Rig.moving ? 2 : 0);
        _reverseClip = reverse && (flags & 4) != 0;
        _backwards = _reverseClip && Reversing(seat);
    }

    private static bool Reversing(WarUnitState s) =>
        s.Body.Velocity.Dot(Vector2.FromAngle((float)s.facing)) < -1;

    internal bool StreamLoop(WarUnitState s, WarRigClock c, WarUnitBatch batch, int row)
    {
        var track = _loop;
        if (track == null) return false;
        _loop = null;
        if (_renderer != batch || _loopBinding != BindingVersion || !_distant ||
            c.weapon_slot != _slot || s.slot != _slot ||
            s.owner_peer > 0 || s.reload_remaining > 0 || s.Weapons.reload_time(_slot) > 0 ||
            s.part_damage.Count != 0 ||
            s.turret_angles.Count != 0 || (_reverseClip && _backwards != Reversing(s))) return false;
        double time = c.clock;
        if (_actionKind != 0)
        {
            if (c.action_pose(s) != _actionKind || s.Weapons.combo != _combo ||
                (_actionKind == WarRigClock.Stagger ? c.state_clip : c.attack_clip) != _actionClip ||
                LoopFlags(s, c, c.moving ? 2 : 0) != _poseFlags) return false;
            time = c.action_clock(s, _actionKind);
        }
        else
        {
            if (c.attack_clip.Length != 0) return false;
            int pose = c.socket_pose(s, true);
            if (pose <= 0 || LoopFlags(s, c, pose) != _poseFlags) return false;
        }
        if (track.Lookup(time, _actionKind == 0) is not { } cell) return false;
        _loop = track;
        c.MovingSample();
        if (_frameKey != cell.Key) ApplyFrame(cell.Key, cell.Values, false);
        if (_actionKind == WarRigClock.Swing) sync_nodes();
        batch.PublishFrame(row, cell.Pose);
        return true;
    }

    internal void InvalidateLoop() => _loop = null;
}

public partial class WarRigClock
{
    internal void MovingSample() => idle_hold_until = clock + _idleDelay;
}
