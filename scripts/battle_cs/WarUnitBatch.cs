using Godot;
using System;
using System.Collections.Generic;

namespace ProjectWar.Battle;

// One renderer per battlefield. Bindings persist across pose changes. No
// per-unit Node2D or RenderingServer command is added for a frame of art.
public partial class WarUnitBatch : Node2D
{
    private readonly record struct Key(Texture2D Page, int Z);
    private readonly Dictionary<Key, Plane> _planes = new();
    private readonly QuadMesh _quad = new() { Size = Vector2.One };
    private readonly ShaderMaterial _atlas = new()
    {
        Shader = new Shader { Code = """
            shader_type canvas_item;
            void vertex() {
                UV = INSTANCE_CUSTOM.xy + vec2(UV.x, 1.0 - UV.y) * INSTANCE_CUSTOM.zw;
            }
            """ }
    };

    internal bool Blending { get; private set; }
    public int uploads { get; private set; }
    public int instances { get; private set; }
    public int draws { get; private set; }
    public int units { get; private set; }

    // Each plane spans the battlefield. Canvas culling can otherwise keep
    // the bounds of the first upload even after all instances have moved.
    // The presentation pass already excludes off-camera units.
    private Aabb _battlefield;
    public void set_battlefield_size(Vector2 size) =>
        _battlefield = new Aabb(0, 0, -1, size.X, size.Y, 2);

    // The composer owns these dense rows until the join. It cannot reach a
    // sprite, a mesh, a material or the canvas via an instance buffer.
    internal sealed class InstanceBuffer
    {
        private const int Stride = 16;
        internal float[] _data = [];
        internal long[] _owners = [];
        internal int _shown;
        internal bool _dirty;
        internal int Count;
        internal bool Reindex;

        // Stable order is important for overlapping sprites. A compacted
        // slot gets a full rewrite even if its new owner is standing still.
        internal void Add(long token, ref int address, in Transform2D root, in Transform2D local,
            in Color color, in Color tint, in Vector4 uv, bool basis, bool moved, bool recolor)
        {
            int slot = Reindex ? (address = Count++) : address;
            if (slot == _owners.Length)
            {
                int n = Math.Max(16, slot * 2);
                Array.Resize(ref _owners, n);
                Array.Resize(ref _data, n * Stride);
            }
            int i = slot * Stride;
            var a = _data;
            if (slot >= _shown || _owners[slot] != token || (token < 0 && (a[i+12] != uv.X || a[i+13] != uv.Y)))
            {
                _owners[slot] = token;
                a[i+12] = uv.X; a[i+13] = uv.Y; a[i+14] = uv.Z; a[i+15] = uv.W;
                basis = moved = recolor = true;
            }
            if (!moved && !recolor) return;
            _dirty = true;
            if (basis)
            {
                var x = root.X * local.X.X + root.Y * local.X.Y;
                var y = root.X * local.Y.X + root.Y * local.Y.Y;
                a[i] = x.X; a[i+1] = y.X;
                a[i+4] = x.Y; a[i+5] = y.Y;
            }
            if (moved)
            {
                var center = root * local.Origin;
                a[i+3] = center.X; a[i+7] = center.Y;
            }
            if (recolor)
            {
                a[i+8] = tint.R * color.R; a[i+9] = tint.G * color.G;
                a[i+10] = tint.B * color.B; a[i+11] = tint.A * color.A;
            }
        }
    }

    internal sealed class Plane
    {
        private readonly MultiMesh _mesh;
        private readonly MultiMeshInstance2D _draw;
        internal readonly InstanceBuffer Buffer = new();
        private int _allocated;

        internal Plane(WarUnitBatch parent, Texture2D page, int z)
        {
            _mesh = new MultiMesh
            {
                TransformFormat = MultiMesh.TransformFormatEnum.Transform2D,
                UseColors = true, UseCustomData = true, Mesh = parent._quad,
                CustomAabb = parent._battlefield
            };
            _draw = new MultiMeshInstance2D
            {
                Multimesh = _mesh, Texture = page, ZIndex = z,
                Material = parent._atlas, Visible = false,
                TextureFilter = TextureFilterEnum.Nearest,
                PhysicsInterpolationMode = PhysicsInterpolationModeEnum.Off
            };
            parent.AddChild(_draw);
        }

        internal bool Flush()
        {
            if (Buffer.Count == 0)
            {
                if (Buffer._shown != 0) _draw.Hide();
                Buffer._shown = 0;
                return false;
            }
            if (_allocated != Buffer._owners.Length)
            {
                _mesh.VisibleInstanceCount = -1;
                _mesh.InstanceCount = _allocated = Buffer._owners.Length;
            }
            bool upload = Buffer._dirty;
            if (upload)
            {
                _mesh.Buffer = Buffer._data;
                Buffer._dirty = false;
            }
            if (Buffer._shown != Buffer.Count)
            {
                _mesh.VisibleInstanceCount = Buffer.Count;
                if (Buffer._shown == 0) _draw.Show();
                Buffer._shown = Buffer.Count;
            }
            return upload;
        }
    }

    internal InstanceBuffer GetPlane(Texture2D page, int z)
    {
        var key = new Key(page, z);
        if (!_planes.TryGetValue(key, out var plane))
            _planes.Add(key, plane = new Plane(this, page, z));
        return plane.Buffer;
    }

    private WarUnitState[] _seats = [];

    // Physical updates replace a complete frame in one pointer swap. Only
    // the roots are double-buffered: immutable art, planes, joints and GPU
    // buffers stay shared. No per-part copies on an interpolated frame.
    private struct DrawRow
    {
        internal WarLayerBatch Rig;
        internal Transform2D Root, Prior;
        internal Color Tint;
        internal int Depth;
        internal long Layout, Pose, Binding;
        internal WarSensorBatch.Group? Lamps;
    }

    private sealed class Frame
    {
        internal DrawRow[] Rows = [];
        internal Pose[] Output = [];
        internal int Count;
        internal void Reserve(int size)
        {
            if (Rows.Length >= size) return;
            Array.Resize(ref Rows, Math.Max(size, Rows.Length * 2));
            Array.Resize(ref Output, Rows.Length);
        }
        internal void Commit(int length)
        {
            if (length < Count)
            {
                Array.Clear(Rows, length, Count - length);
                Array.Clear(Output, length, Count - length);
            }
            Count = length;
        }
    }

    private Frame _front = new(), _back = new();
    private WarBattleGrid? _grid;
    private WarSensorBatch? _lights;
    private long _lightGeneration;
    private bool _reindex, _invalid;
    internal void InvalidateBindings() => _invalid = true;
    internal bool CanInterpolate(WarBattleGrid grid) =>
        !_invalid && _seats == grid.Seats && _front.Count != 0;

    public long snapshots { get; private set; }
    public long stable_submissions { get; private set; }
    public long unchanged_rigs { get; internal set; }

    public override void _ExitTree()
    {
        foreach (var seat in _seats) seat.draw_rig?.release_draw();
        _seats = [];
        _front = new();
        _back = new();
        _grid = null;
        _lights = null;
    }

    public void submit(WarBattleGrid grid, WarSensorBatch? sensors)
    {
        _grid = grid;
        using (grid.Sections?.Measure("view_capture"))
        {
            Blending = IsPhysicsInterpolatedAndEnabled();
            _seats = grid.Seats;
            _back.Reserve(_seats.Length);
            int length = 0;
            long lightGeneration = sensors?.Generation ?? 0;
            bool sameLights = ReferenceEquals(_lights, sensors) && lightGeneration == _lightGeneration;
            _lightGeneration = lightGeneration;
            _lights = sensors;
            _reindex = false;
            foreach (var seat in _seats)
            {
                var rig = seat.draw_rig;
                if (rig == null) continue;
                var body = seat.Body;
                var visual = seat.Display;
                if (!seat.presentation_active || seat.hp <= 0 ||
                    seat.fog_visibility < 1 || seat.is_player || seat.owner_peer > 0 ||
                    !visual.IsVisibleInTree() || visual.Material != null)
                {
                    rig.release_draw();
                    continue;
                }
                ref var row = ref _back.Rows[length];
                row.Rig = rig;
                row.Root = WarLayerBatch.ReadRoot(body, visual);
                row.Tint = body.Modulate * visual.Modulate;
                row.Depth = body.ZIndex + visual.ZIndex;
                ref readonly var old = ref (length < _front.Count ? ref _front.Rows[length] : ref row);
                bool same = length < _front.Count && ReferenceEquals(old.Rig, rig);
                row.Lamps = same && sameLights ? old.Lamps : sensors?.GroupFor(rig);
                row.Binding = rig.BindingVersion;
                if (!same || !sameLights || row.Lamps?.Dirty == true || row.Binding != old.Binding ||
                    row.Depth != old.Depth || rig.PoseVersion != old.Pose)
                    sensors?.Capture(row.Lamps, row.Depth);
                rig.Capture(this, row.Depth, row.Tint);
                row.Prior = rig.Previous(row.Root);
                row.Layout = rig.LayoutVersion;
                row.Pose = rig.PoseVersion;
                if (!same || row.Layout != old.Layout) _reindex = true;
                ++length;
            }
            _reindex |= length != _front.Count;
            _back.Commit(length);
            (_front, _back) = (_back, _front);
            _invalid = false;
            ++snapshots;
        }
        Render(sensors);
    }

    internal void Present(WarSensorBatch? sensors)
    {
        if (_grid == null) return;
        if (!ReferenceEquals(_lights, sensors) || _lightGeneration != (sensors?.Generation ?? 0) || !CanInterpolate(_grid))
        {
            submit(_grid, sensors);
            return;
        }
        // An intermediate pose can change a cell or a lamp without
        // changing the binding. Touch just those rows, never the actor nodes.
        using (_grid.Sections?.Measure("view_capture"))
        {
            for (int i = 0; i < _front.Count; ++i)
            {
                ref var row = ref _front.Rows[i];
                var rig = row.Rig;
                if (row.Pose == rig.PoseVersion && row.Lamps?.Dirty != true) continue;
                sensors?.Capture(row.Lamps, row.Depth);
                rig.Capture(this, row.Depth, row.Tint);
                row.Pose = rig.PoseVersion;
                if (row.Layout != rig.LayoutVersion)
                {
                    row.Layout = rig.LayoutVersion;
                    _reindex = true;
                }
            }
        }
        Render(sensors);
    }

    // Only these plain managed references and values cross the thread
    // boundary. The same interpolation result feeds the LEDs and the rig.
    private readonly record struct Pose(WarLayerBatch.Composition Parts,
        Transform2D World, Color Tint, long Layout, long Revision);

    internal struct Totals
    {
        internal int Units, Instances, Baked, Saved, Unchanged;
    }

    private sealed class Composer
    {
        private Pose[] _poses = [];
        private int _length;
        private bool _reindex;
        internal Totals Result;
        private BattleWork? _work;
        internal double[] Stats() => _work?.Statistics() ?? [0, 0, 0, 0];

        internal void Start(Pose[] poses, int length, bool reindex)
        {
            _poses = poses;
            _length = length;
            _reindex = reindex;
            if (length >= 80 && BattleWork.Available)
                (_work ??= new BattleWork(Pack)).Start();
            else Pack();
        }

        private void Pack()
        {
            Totals totals = default;
            for (int i = 0; i < _length; ++i)
            {
                ref readonly var row = ref _poses[i];
                int count = row.Parts.Emit(ref totals, row.World, row.Tint, _reindex, row.Layout, row.Revision);
                if (count != 0) ++totals.Units;
                totals.Instances += count;
            }
            Result = totals;
        }

        internal void Finish()
        {
            try { _work?.Finish(); }
            finally { _poses = []; }
        }
    }

    private readonly Composer _composer = new();
    public double[] composition_work() => _composer.Stats();

    private void Render(WarSensorBatch? sensors)
    {
        var sections = _grid?.Sections;
        uploads = draws = 0;
        float fraction = Blending ? (float)Engine.GetPhysicsInterpolationFraction() : 1f;
        var root = GlobalTransform;
        bool transformed = root != Transform2D.Identity;
        var inverse = transformed ? root.AffineInverse() : Transform2D.Identity;
        using (sections?.Measure("view_compose"))
        {
            if (!_reindex) ++stable_submissions;
            foreach (var plane in _planes.Values)
            {
                plane.Buffer.Reindex = _reindex;
                if (_reindex) plane.Buffer.Count = 0;
            }
            for (int i = 0; i < _front.Count; ++i)
            {
                ref readonly var item = ref _front.Rows[i];
                var world = WarLayerBatch.Blend(item.Prior, item.Root, fraction);
                if (transformed) world = inverse * world;
                _front.Output[i] = new Pose(item.Rig.Parts, world, item.Tint, item.Layout, item.Pose);
            }
            _composer.Start(_front.Output, _front.Count, _reindex);
            _reindex = false;
        }
        using (sections?.Measure("view_upload"))
        {
            try
            {
                if (sensors != null)
                {
                    for (int i = 0; i < _front.Count; ++i)
                    {
                        ref readonly var pose = ref _front.Output[i];
                        sensors.Collect(_front.Rows[i].Lamps, pose.World, pose.Tint);
                    }
                    sensors.submit();
                }
            }
            finally { _composer.Finish(); }
            var result = _composer.Result;
            units = result.Units;
            instances = result.Instances;
            baked_draws = result.Baked;
            total_baked_draws += result.Baked;
            saved_parts = result.Saved;
            unchanged_rigs += result.Unchanged;
            foreach (var plane in _planes.Values)
            {
                if (plane.Buffer.Count != 0) ++draws;
                if (plane.Flush()) ++uploads;
            }
        }
    }
}
