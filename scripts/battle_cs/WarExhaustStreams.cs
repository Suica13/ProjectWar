using Godot;
using System;
using System.Collections.Generic;
using GArray = Godot.Collections.Array;

namespace ProjectWar.Battle;

/// <summary>
/// Per-battle exhaust geometry. Keep authored nozzle offsets, including SFS
/// outlets, separate from actors. No nodes or textures survive a battlefield.
/// </summary>
public partial class WarExhaustStreams : RefCounted
{
    private readonly record struct Outlet(Vector2 Point, double Width, Transform2D Jet);
    private sealed class Path
    {
        internal Vector2[] Tips = [];
        internal int Count;
        internal long LastSample = -1;
    }

    private readonly List<Outlet[]> _hulls = new();
    private readonly Dictionary<int, Path> _paths = new();
    private MultiMesh _trails = null!;
    private int _limit;
    private long _sample;
    private double _clock;

    public void configure(MultiMesh trails, int limit)
    {
        _trails = trails;
        _limit = limit;
        _expiry = new double[limit];
    }

    public int register_hull(GArray mounts)
    {
        var outlets = new Outlet[mounts.Count];
        for (int i = 0; i < outlets.Length; i++)
        {
            using var entry = mounts[i];
            var nozzle = entry.AsGodotObject();
            outlets[i] = new(nozzle.Get("point").AsVector2(), nozzle.Get("width").AsDouble(),
                nozzle.Get("jet").AsTransform2D());
        }
        _hulls.Add(outlets);
        return _hulls.Count - 1;
    }

    // A missing sample breaks the path (e.g. fog, parking or leaving the
    // screen). Never connect two separated nozzle tracks on re-entry.
    private double[] _expiry = [];
    private int _cursor, _count, _high;
    private Vector3I Ring => new(_cursor, _count, _high);

    // Empty ticks still interrupt interpolation. Avoid copying four packed
    // arrays across the language boundary if the battlefield is quiet.
    public void break_paths() => ++_sample;

    public void reset_paths()
    {
        _paths.Clear();
        _cursor = _count = _high = 0;
    }

    public double[] expiry()
    {
        var times = new double[_count];
        for (int i = 0; i < _count; i++)
            times[i] = _expiry[(_cursor + _limit - _count + i) % _limit];
        return times;
    }

    public Vector3I retire(double clock)
    {
        while (_count > 0)
        {
            int slot = (_cursor + _limit - _count) % _limit;
            if (clock < _expiry[slot]) break;
            _trails.SetInstanceColor(slot, new Color(1,1,1,0));
            _count--;
        }
        if (_count == 0) _cursor = _high = 0;
        return Ring;
    }

    public Vector3I manual(double clock, Vector2 start, Vector2 end, Vector2 drift, double width, Color tint, double life)
    {
        _clock = clock;
        Write(start, end, drift, width, tint, life);
        return Ring;
    }

    public Vector3I paths(double clock, int count, int[] ids, int[] handles, Vector2[] frames, Color[] colors, double[] bends)
    {
        _clock = clock;
        ++_sample;
        for (int i = 0; i < count; ++i)
        {
            int j = i * 3;
            var body = new Transform2D(frames[j], frames[j+1], frames[j+2]);
            Emit(ids[i], handles[i] >> 1, body, colors[i], bends[i], (handles[i]&1) != 0 ? 0.32 : 0.46);
        }
        return Ring;
    }

    private void Emit(int id, int hull, Transform2D body, Color tint, double bend, double life)
    {
        if (!_paths.TryGetValue(id, out var path)) _paths[id] = path = new Path();
        var mounts = _hulls[hull];
        if (mounts.Length > path.Tips.Length) Array.Resize(ref path.Tips, mounts.Length);
        int previous = path.LastSample == _sample - 1 ? path.Count : 0;
        var axis = body.X.Normalized();
        var offset = -axis * 24.0f + new Vector2(-axis.Y, axis.X) * (float)bend * 6.5f;
        var drift = -axis * 94.0f;
        for (int i = 0; i < mounts.Length; i++)
        {
            ref readonly var mount = ref mounts[i];
            var p = body * mount.Point + offset * (float)mount.Width;
            var old = path.Tips[i];
            var end = i < previous && p.DistanceSquaredTo(old) < 22500 ? old : p - axis * 15;
            path.Tips[i] = p;
            Write(p, end, drift, mount.Width * 16, tint, life);
        }
        path.Count = mounts.Length;
        path.LastSample = _sample;
    }

    private void Write(Vector2 p, Vector2 end, Vector2 drift, double width, Color tint, double life)
    {
        var direction = end - p;
        double length = Math.Max(1, direction.Length());
        var unit = direction.LengthSquared() > 0.001 ? direction.Normalized() : Vector2.Right;
        var side = unit.Orthogonal();
        int slot = _cursor;
        _expiry[slot] = _clock + life;
        _count = Math.Min(_limit, _count + 1);
        _high = Math.Max(_high, slot + 1);
        _cursor = (slot + 1) % _limit;
        _trails.SetInstanceTransform2D(slot, new Transform2D(unit * (float)length, side * (float)width, (p + end) / 2));
        _trails.SetInstanceColor(slot, tint);
        _trails.SetInstanceCustomData(slot, new Color((float)(_clock % 2.0), (float)life,
            (float)(drift.Dot(unit) / length), (float)(drift.Dot(side) / width)));
    }

    // 2D MultiMesh rows are two padded basis vectors and one custom Color.
    // Upload each live stream once while keeping pilot and SFS render layers.
    private sealed class Plumes(MultiMesh jets)
    {
        private readonly int _limit = jets.InstanceCount;
        private readonly float[] _data = new float[jets.InstanceCount * 12];
        internal int Count;
        internal void Put(Transform2D t, Color state)
        {
            if (Count >= _limit) return;
            int i = Count++ * 12;
            _data[i] = t.X.X;
            _data[i + 1] = t.Y.X;
            _data[i + 3] = t.Origin.X;
            _data[i + 4] = t.X.Y;
            _data[i + 5] = t.Y.Y;
            _data[i + 7] = t.Origin.Y;
            _data[i + 8] = state.R;
            _data[i + 9] = state.G;
            _data[i + 10] = state.B;
            _data[i + 11] = state.A;
        }

        internal void Flush()
        {
            if (Count > 0) jets.Buffer = _data;
            if (jets.VisibleInstanceCount != Count) jets.VisibleInstanceCount = Count;
            Count = 0;
        }
    }

    private Plumes[] _jets = [];

    public void bind_jets(MultiMesh units, MultiMesh pilots, MultiMesh mounts)
        => _jets = [new(units), new(pilots), new(mounts)];

    public void flush_jets()
    {
        foreach (var target in _jets) target.Flush();
    }

    public void flames(int count, int[] handles, Vector2[] frames, Color[] colors)
    {
        for (int i = 0; i < count; i++)
        {
            var target = _jets[handles[i] & 3];
            int j = i * 3;
            var body = new Transform2D(frames[j], frames[j+1], frames[j+2]);
            foreach (ref readonly var nozzle in _hulls[handles[i] >> 2].AsSpan())
                target.Put(body * nozzle.Jet, colors[i]);
        }
        flush_jets();
    }
}
