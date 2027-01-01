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

    internal sealed class Plane
    {
        private readonly MultiMesh _mesh;
        private readonly MultiMeshInstance2D _draw;
        private const int Stride = 16;
        private float[] _data = [];
        private long[] _owners = [];
        private int _allocated, _shown;
        private bool _dirty;
        internal int Count;

        internal Plane(WarUnitBatch parent, Texture2D page, int z)
        {
            _mesh = new MultiMesh
            {
                TransformFormat = MultiMesh.TransformFormatEnum.Transform2D,
                UseColors = true, UseCustomData = true, Mesh = parent._quad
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

        // Stable order is important for overlapping sprites. A compacted
        // slot gets a full rewrite even if its new owner is standing still.
        internal void Add(long token, in Transform2D root, in Transform2D local,
            in Color color, in Color tint, in Vector4 uv, bool basis, bool moved, bool recolor)
        {
            int slot = Count++;
            if (slot == _owners.Length)
            {
                int n = Math.Max(16, slot * 2);
                Array.Resize(ref _owners, n);
                Array.Resize(ref _data, n * Stride);
            }
            int i = slot * Stride;
            var a = _data;
            if (_owners[slot] != token || (token < 0 && (a[i+12] != uv.X || a[i+13] != uv.Y)))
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

        internal bool Flush()
        {
            if (Count == 0)
            {
                if (_shown != 0) _draw.Hide();
                _shown = 0;
                return false;
            }
            if (_allocated != _owners.Length)
            {
                _mesh.VisibleInstanceCount = -1;
                _mesh.InstanceCount = _allocated = _owners.Length;
            }
            bool upload = _dirty;
            if (upload)
            {
                _mesh.Buffer = _data;
                _dirty = false;
            }
            if (_shown != Count)
            {
                _mesh.VisibleInstanceCount = Count;
                if (_shown == 0) _draw.Show();
                _shown = Count;
            }
            return upload;
        }
    }

    internal Plane GetPlane(Texture2D page, int z)
    {
        var key = new Key(page, z);
        if (!_planes.TryGetValue(key, out var plane))
            _planes.Add(key, plane = new Plane(this, page, z));
        return plane;
    }

    private WarUnitState[] _seats = [];

    // Capture scene properties after simulation. Intermediate display frames
    // interpolate the same roots without reading every Godot node again.
    private readonly record struct DrawRow(WarLayerBatch Rig, Transform2D Root, Color Tint, int Depth, long Binding);
    private DrawRow[] _view = [];
    private int _length;

    internal bool CanInterpolate(WarBattleGrid grid)
    {
        if (_seats != grid.Seats || _length == 0) return false;
        for (int i = 0; i < _length; ++i)
            if (_view[i].Rig.BindingVersion != _view[i].Binding) return false;
        return true;
    }

    public override void _ExitTree()
    {
        foreach (var seat in _seats) seat.draw_rig?.release_draw();
        _seats = [];
        _view = [];
        _length = 0;
    }

    public void submit(WarBattleGrid grid, WarSensorBatch? sensors)
    {
        Blending = IsPhysicsInterpolatedAndEnabled();
        _seats = grid.Seats;
        if (_view.Length < _seats.Length) Array.Resize(ref _view, _seats.Length);
        int previous = _length;
        _length = 0;
        foreach (var seat in _seats)
        {
            var rig = seat.draw_rig;
            if (rig == null) continue;
            var body = seat.Body;
            var visual = seat.Display;
            if (grid.Seats.Length < 16 || !seat.presentation_active || seat.hp <= 0 ||
                seat.fog_visibility < 1 || seat.is_player || seat.owner_peer > 0 ||
                !visual.IsVisibleInTree() || visual.Material != null)
            {
                rig.release_draw();
                continue;
            }
            _view[_length++] = new(rig, WarLayerBatch.ReadRoot(body, visual), body.Modulate * visual.Modulate,
                body.ZIndex + visual.ZIndex, rig.BindingVersion);
        }
        if (_length < previous) Array.Clear(_view, _length, previous - _length);
        Present(sensors);
    }

    internal void Present(WarSensorBatch? sensors)
    {
        uploads = instances = draws = units = baked_draws = saved_parts = 0;
        float fraction = Blending ? (float)Engine.GetPhysicsInterpolationFraction() : 1f;
        foreach (var plane in _planes.Values) plane.Count = 0;
        var root = GlobalTransform;
        bool transformed = root != Transform2D.Identity;
        var inverse = transformed ? root.AffineInverse() : Transform2D.Identity;
        for (int i = 0; i < _length; ++i)
        {
            ref readonly var item = ref _view[i];
            var world = item.Rig.Blend(item.Root, fraction);
            if (transformed) world = inverse * world;
            sensors?.Collect(item.Rig, world, item.Tint, item.Depth);
            int count = item.Rig.Emit(this, world, item.Depth, item.Tint);
            if (count != 0) ++units;
            instances += count;
        }
        sensors?.submit();
        foreach (var plane in _planes.Values)
        {
            if (plane.Count != 0) ++draws;
            if (plane.Flush()) ++uploads;
        }
    }
}
