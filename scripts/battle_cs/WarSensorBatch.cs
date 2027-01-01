using System;
using System.Collections.Generic;
using Godot;
using RS = Godot.RenderingServer;

namespace ProjectWar.Battle;

/// <summary>
/// Combine the already baked additive masks of distant lenses at equal
/// canvas depth. Keep the sprite, its material and its logical visibility
/// intact: closed visors, frame changes, paint and debris use that source.
/// </summary>
public partial class WarSensorBatch : Node2D
{
    private const int Side = 512, PageLimit = 4;
    private static readonly StringName Source = "_sensor_halo_source";

    public int batched { get; private set; }
    public int draws { get; private set; }
    public int registered => _entries.Count;
    private static readonly StringName NativeLayers = "native_layers";
    private readonly List<Entry> _entries = new();
    private readonly Dictionary<WarLayerBatch, Group> _rigs = new(ReferenceEqualityComparer.Instance);
    private long _frame = 1;
    private int _submitted;
    private readonly Dictionary<ulong, Patch> _patches = new();
    private readonly List<Page> _pages = new();
    private readonly Dictionary<(int Page, int Z), Plane> _planes = new();

    // A lamp's texture and colour rarely change. Signal callbacks invalidate
    // that cache without polling scene properties for every light every draw.
    internal sealed class Group
    {
        internal readonly List<Entry> Entries = new(2);
        internal bool Dirty = true;
    }

    internal long Generation { get; private set; }
    internal Group? GroupFor(WarLayerBatch rig) => _rigs.GetValueOrDefault(rig);

    internal sealed class Entry(Sprite2D lamp, Sprite2D lens, WarLayerBatch rig, Group group)
    {
        public readonly Sprite2D Lamp = lamp, Lens = lens;
        public readonly WarLayerBatch Rig = rig;
        public bool Retired, Dirty = true, Grouped, Eligible;
        public long Binding = long.MinValue, Pose, Seen;
        public WarLayerBatch.Layer? Track;
        public Plane? Batch;
        public int Depth;
        public Transform2D LampPose;
        public Patch Patch = new(-1, default, default);
        public Transform2D Local;
        public Color Tint;
        public int Offset;
        private bool _submitted;

        public void Invalidate() => group.Dirty = Dirty = true;
        public void Retire()
        {
            group.Dirty = Retired = true;
            Submit(false);
        }

        public void Disconnect()
        {
            Submit(false);
            if (!GodotObject.IsInstanceValid(Lamp)) return;
            Lamp.TextureChanged -= Invalidate;
            Lamp.VisibilityChanged -= Invalidate;
            Lamp.TreeExiting -= Retire;
        }

        public void Submit(bool value)
        {
            if (_submitted == value) return;
            _submitted = value;
            Rig.SetGroupedLens(Lens, value);
            if (GodotObject.IsInstanceValid(Lamp))
                RS.CanvasItemSetVisibilityLayer(Lamp.GetCanvasItem(), value ? 0u : Lamp.VisibilityLayer);
        }
    }

    public void register_led(Sprite2D led, Node2D visual, Node2D actor)
    {
        if (visual.Get(NativeLayers).AsGodotObject() is not WarLayerBatch rig ||
            led.GetParent() is not Sprite2D lens || lens.GetParent() != visual ||
            visual.GetParent() != actor || !led.ZAsRelative || !lens.ZAsRelative ||
            !visual.ZAsRelative || !actor.ZAsRelative) return;
        if (!_rigs.TryGetValue(rig, out var lights))
        {
            _rigs.Add(rig, lights = new Group());
            ++Generation;
        }
        var entry = new Entry(led, lens, rig, lights);
        lights.Entries.Add(entry);
        lights.Dirty = true;
        _entries.Add(entry);
        led.TextureChanged += entry.Invalidate;
        led.VisibilityChanged += entry.Invalidate;
        led.TreeExiting += entry.Retire;
    }

    internal readonly record struct Patch(int Page, Rect2 Local, Rect2 UV);

    internal sealed class Page
    {
        public readonly Image Pixels = Image.CreateEmpty(Side, Side, false, Image.Format.Rgba8);
        public ImageTexture? Texture;
        private int _x, _y, _row;
        private bool _dirty;

        public bool Insert(Image source, Rect2I area, out Rect2 uv)
        {
            uv = default;
            int width = area.Size.X + 2, height = area.Size.Y + 2;
            if (_x + width > Side)
            {
                _y += _row;
                _x = _row = 0;
            }
            if (_y + height > Side) return false;
            // One empty texel around each mask isolates the original linear
            // halo from its neighbours. The shader still fetches the exact
            // alpha texel for the lens itself.
            Vector2I offset = new(_x + 1, _y + 1);
            Pixels.BlitRect(source, area, offset);
            uv = new Rect2((Vector2)offset / Side, (Vector2)area.Size / Side);
            _x += width;
            _row = Math.Max(_row, height);
            _dirty = true;
            return true;
        }

        public void Upload()
        {
            if (!_dirty) return;
            if (Texture == null) Texture = ImageTexture.CreateFromImage(Pixels);
            else Texture.Update(Pixels);
            _dirty = false;
        }
    }

    private bool FindPatch(Sprite2D lamp, Texture2D texture, out Patch patch)
    {
        ulong key = texture.GetInstanceId();
        if (_patches.TryGetValue(key, out patch)) return patch.Page >= 0;
        patch = new(-1, default, default);
        // Never read back the GPU texture. Unknown textures stay local.
        if (!texture.HasMeta(Source) || texture.GetMeta(Source).AsGodotObject() is not Image image) return false;
        Rect2I bounds = new(Vector2I.Zero, image.GetSize());
        // GetUsedRect sees the opaque lens. The soft light lives exclusively
        // in RGB and extends five texels beyond it, plus one for filtering.
        Rect2I lit = image.GetUsedRect();
        Rect2I area = lit.Size == Vector2I.Zero ? bounds : lit.Grow(6).Intersection(bounds);
        if (area.Size.X + 2 <= Side && area.Size.Y + 2 <= Side)
        {
            for (int i = Math.Max(0, _pages.Count - 1); i < PageLimit; i++)
            {
                if (i == _pages.Count) _pages.Add(new Page());
                if (!_pages[i].Insert(image, area, out var uv)) continue;
                patch = new(i, new Rect2(lamp.GetRect().Position + (Vector2)area.Position, (Vector2)area.Size), uv);
                break;
            }
        }
        _patches[key] = patch;
        return patch.Page >= 0;
    }

    internal sealed class Plane
    {
        public readonly Rid Canvas;
        private int[] _indices = [];
        private Vector2[] _points = [], _uv = [];
        private Color[] _colors = [];
        private int _count;
        private bool _dirty;
        private int _submitted;

        public Plane(Rid parent, int z)
        {
            Canvas = RS.CanvasItemCreate();
            RS.CanvasItemSetParent(Canvas, parent);
            RS.CanvasItemSetZIndex(Canvas, z);
            RS.CanvasItemSetUseParentMaterial(Canvas, true);
            RS.CanvasItemSetDefaultTextureFilter(Canvas, RS.CanvasItemTextureFilter.Linear);
        }

        public void Add(in Transform2D transform, in Patch patch, in Color tint)
        {
            int i = _count * 4;
            if (i == _points.Length)
            {
                int size = Math.Max(8, _count * 2);
                Array.Resize(ref _points, size * 4);
                Array.Resize(ref _uv, size * 4);
                Array.Resize(ref _colors, size * 4);
                Array.Resize(ref _indices, size * 6);
                for (int n = _count; n < size; ++n)
                {
                    int k = n * 6, m = n * 4;
                    _indices[k] = _indices[k + 3] = m;
                    _indices[k + 1] = m + 1;
                    _indices[k + 2] = _indices[k + 4] = m + 2;
                    _indices[k + 5] = m + 3;
                }
            }
            ++_count;
            Vector2 a = patch.Local.Position, b = patch.Local.End;
            Vector2 p0 = transform * a, p2 = transform * b;
            Vector2 p1 = transform * new Vector2(b.X, a.Y), p3 = transform * new Vector2(a.X, b.Y);
            // Stable compacted rows are allowed to stay on the canvas. This
            // handles both static rigs and duplicate render calls within a tick.
            if (_points[i] != p0 || _points[i + 2] != p2 || _points[i + 1] != p1 || _points[i + 3] != p3)
            {
                _points[i] = p0;
                _points[i + 1] = p1;
                _points[i + 2] = p2;
                _points[i + 3] = p3;
                _dirty = true;
            }
            if (_colors[i] != tint)
            {
                _colors[i] = _colors[i + 1] = _colors[i + 2] = _colors[i + 3] = tint;
                _dirty = true;
            }
            a = patch.UV.Position;
            b = patch.UV.End;
            if (_uv[i] == a && _uv[i + 2] == b) return;
            _dirty = true;
            _uv[i] = a;
            _uv[i + 1] = new(b.X, a.Y);
            _uv[i + 2] = b;
            _uv[i + 3] = new(a.X, b.Y);
        }

        public bool Flush(Page page)
        {
            if (_count == _submitted && !_dirty)
            {
                _count = 0;
                return _submitted != 0;
            }
            if (_submitted != 0) RS.CanvasItemClear(Canvas);
            _dirty = false;
            _submitted = _count;
            if (_count == 0) return false;
            int vertices = _count * 4;
            RS.CanvasItemAddTriangleArray(Canvas, _indices.AsSpan(0, _count * 6),
                _points.AsSpan(0, vertices), _colors.AsSpan(0, vertices), _uv.AsSpan(0, vertices),
                ReadOnlySpan<int>.Empty, ReadOnlySpan<float>.Empty, page.Texture!.GetRid(), -1);
            _count = 0;
            return true;
        }
    }

    private void Update(Entry e)
    {
        var lamp = e.Lamp;
        e.Batch = null;
        e.Binding = e.Rig.BindingVersion;
        e.Track = e.Rig.Track(e.Lens);
        bool grouped = e.Grouped = lamp.ZIndex == 1;
        if (grouped && e.Dirty)
        {
            e.Dirty = false;
            if (!lamp.IsVisibleInTree() || lamp.Texture is not { } texture || lamp.Material != Material ||
                lamp.VisibilityLayer != VisibilityLayer || !FindPatch(lamp, texture, out e.Patch))
                e.Patch = new(-1, default, default);
            else
                e.Tint = e.Lens.Modulate * lamp.Modulate * lamp.SelfModulate;
        }
        e.Pose = e.Track?.Revision ?? e.Rig.PoseVersion;
        e.Eligible = grouped && e.Patch.Page >= 0;
        if (!e.Eligible) return;
        e.LampPose = lamp.Transform;
        e.Local = (e.Track is { Pending: true } ? e.Track.Sample.Local : e.Lens.Transform) * e.LampPose;
        e.Offset = e.Lens.ZIndex + 1;
    }

    // All scene queries, changes to visibility masks and creation of a new
    // plane happen at the snapshot boundary, never in the matrix loop.
    internal void Capture(Group? lights, int z)
    {
        if (lights == null) return;
        lights.Dirty = false;
        foreach (var e in lights.Entries)
        {
            if (e.Retired) continue;
            var rig = e.Rig;
            if (e.Binding != rig.BindingVersion || (e.Grouped && e.Dirty))
                Update(e);
            else if (e.Eligible)
            {
                // A knee or weapon movement does not invalidate a head lamp.
                // Timed (scripted) lenses still follow their rig pose clock.
                long pose = e.Track?.Revision ?? rig.PoseVersion;
                if (e.Pose != pose)
                {
                    e.Pose = pose;
                    e.Local = (e.Track is { Pending: true } ? e.Track.Sample.Local : e.Lens.Transform) * e.LampPose;
                }
            }
            e.Submit(e.Eligible);
            if (!e.Eligible) continue;
            int depth = z + e.Offset;
            var plane = e.Batch;
            if (plane == null || e.Depth != depth)
            {
                var key = (e.Patch.Page, depth);
                if (!_planes.TryGetValue(key, out plane))
                {
                    plane = new(GetCanvasItem(), depth);
                    _planes.Add(key, plane);
                }
                e.Depth = depth;
                e.Batch = plane;
            }
        }
    }

    internal void Collect(Group? lights, in Transform2D world, in Color color)
    {
        if (lights == null) return;
        foreach (var e in lights.Entries)
        {
            if (e.Retired || e.Seen == _frame) continue;
            e.Seen = _frame;
            if (!e.Eligible) continue;
            e.Batch!.Add(world * e.Local, e.Patch, color * e.Tint);
            ++_submitted;
        }
    }

    public void submit()
    {
        batched = _submitted;
        _submitted = draws = 0;
        for (int i = _entries.Count - 1; i >= 0; --i)
        {
            var e = _entries[i];
            if (e.Seen != _frame) e.Submit(false);
            if (!e.Retired) continue;
            e.Disconnect();
            var lights = _rigs[e.Rig];
            lights.Entries.Remove(e);
            if (lights.Entries.Count == 0)
            {
                _rigs.Remove(e.Rig);
                ++Generation;
            }
            _entries[i] = _entries[^1];
            _entries.RemoveAt(_entries.Count - 1);
        }
        ++_frame;
        foreach (var page in _pages) page.Upload();
        foreach (var pair in _planes)
            if (pair.Value.Flush(_pages[pair.Key.Page])) ++draws;
    }

    public override void _ExitTree()
    {
        foreach (var entry in _entries) entry.Disconnect();
        _rigs.Clear();
        ++Generation;
        foreach (var plane in _planes.Values) RS.FreeRid(plane.Canvas);
        _planes.Clear();
        _patches.Clear();
        foreach (var page in _pages)
        {
            page.Texture?.Dispose();
            page.Pixels.Dispose();
        }
        _pages.Clear();
        _entries.Clear();
        batched = draws = _submitted = 0;
    }
}
