using Godot;
using System;
using System.Collections.Generic;
using GArray = Godot.Collections.Array;

namespace ProjectWar.Battle;

/// <summary>One instance per visual build. Timed cells still advance in gm_visual.gd.</summary>
public partial class WarLayerBatch : RefCounted
{
    internal sealed class Layer(Sprite2D sprite, Bone bone, int attachment)
    {
        internal readonly Sprite2D Sprite = sprite;
        internal readonly Bone Bone = bone;
        internal readonly bool Socket = attachment != 0;
        internal readonly bool OwnDraw = attachment == 2;
        internal Part? Draw;
        internal long Revision;
        internal Joint Sample;
        internal bool Pending;

        internal void Sync()
        {
            if (!Pending) return;
            Pending = false;
            if (!IsInstanceValid(Sprite)) return;
            Sprite.Position = Sample.Local.Origin;
            Sprite.Rotation = Sample.Rotation;
            Sprite.ResetPhysicsInterpolation();
        }
    }

    private Layout? _layout;
    private bool _distant, _pending;

    // Expensive readback consumers (debris, contact masks and interaction
    // outlines) call this on demand. Normal muzzle/arm sockets stay live.
    public void sync_nodes()
    {
        if (!_pending) return;
        foreach (var layer in _layers) layer.Sync();
        _pending = false;
    }

    internal void SetDistant(bool distant)
    {
        if (!distant) sync_nodes();
        _distant = distant;
    }

    private readonly List<Layer> _bindings = new();
    private readonly List<Layer> _layers = new();
    private sealed class Caster(Sprite2D sprite)
    {
        public readonly Sprite2D Sprite = sprite;
        public Texture2D? Sheet;
        public Rect2 Rect, Source;
        public int Frame = -1;
        public long Binding = -1, Revision;
        public Layer? Track;
        public Transform2D Local;
    }

    private readonly List<Caster> _casters = new();
    private double[]? _previous;

    // PoseFrame.values is immutable. Only copy a packed array across the
    // language boundary on the first use of that frame, across all units.
    // Cache IDs and numbers only, never the actors or their painted textures.
    private const int FrameLimit = 2048;
    private static readonly Dictionary<long, double[]> Frames = new(FrameLimit);
    private static readonly long[] Keys = new long[FrameLimit];
    private static int _cursor;

    public int register_layer(Sprite2D sprite, int index, double x, double y, double height,
        double angle, double rotation, Vector2 offset, Vector2 scale, int attachment)
    {
        _bindings.Add(new Layer(sprite, new Bone(index, x, y, height, angle, rotation, offset, scale), attachment));
        return _bindings.Count - 1;
    }

    public void configure(int[] active)
    {
        // A weapon swap can temporarily hide a baked layer. Keep its
        // immutable rig binding and revalidate it on the next eligible draw.
        _frameKey = 0;
        _renderer?.InvalidateBindings();
        ++BindingVersion;
        ++PoseVersion;
        ReleaseParts();
        _layers.Clear();
        _previous = null;
        foreach (int index in active)
            if ((uint)index < _bindings.Count) _layers.Add(_bindings[index]);
    }

    public void submit(long key, Variant packed, bool force)
    {
        if (!Frames.TryGetValue(key, out var values))
        {
            values = packed.AsFloat64Array();
            Frames.Remove(Keys[_cursor]);
            Frames.Add(key, values);
            Keys[_cursor] = key;
            _cursor = (_cursor + 1) % FrameLimit;
        }
        ApplyFrame(key, values, force);
    }

    private void ApplyFrame(long key, double[] values, bool force)
    {
        _frameKey = key;
        var last = !force && _previous?.Length == values.Length ? _previous : null;
        var batch = _distant ? _renderer : null;
        Joint[]? pose = null;
        if (batch != null && Parts.Layers.Count > 0)
        {
            _layout ??= batch.LayoutFor(_layers);
            pose = _layout.Solve(key, values, batch);
        }
        for (int j = 0; j < _layers.Count; j++)
        {
            var layer = _layers[j];
            int i = layer.Bone.Index;
            if (i < 0 || i + 3 >= values.Length) continue;
            bool rotated = last == null || last[i + 2] != values[i + 2];
            if (!rotated && last![i] == values[i] && last[i + 1] == values[i + 1] &&
                last[i + 3] == values[i + 3]) continue;
            ++layer.Revision;
            var sample = pose == null ? layer.Bone.Solve(values, rotated && layer.Draw != null) : pose[j];
            if (pose != null && !layer.Socket && layer.Draw is { } part)
            {
                // These leaves are masked on the scene canvas. Their sampled
                // matrix is already final; never write it to Godot to read it
                // straight back on the next MultiMesh submission.
                layer.Sample = sample;
                layer.Pending = _pending = true;
                part.Sample(sample.Local);
                ++batch!.deferred_updates;
                continue;
            }
            var sprite = layer.Sprite;
            if (!IsInstanceValid(sprite)) continue;
            sprite.Position = sample.Local.Origin;
            if (rotated) sprite.Rotation = sample.Rotation;
            // Live sockets must still update their scene transform. The
            // atlas already knows its authored basis; don't read it back.
            if (layer.Draw is { } draw)
            {
                if (rotated) draw.Sample(sample.Local);
                else draw.Move(sample.Local.Origin);
            }
        }
        ++PoseVersion;
        _previous = values;
    }

    // Keep logical visibility intact. Only mask the ordinary canvas command
    // for layers transferred to the common atlas.
    internal sealed class Part(WarUnitBatch.InstanceBuffer plane, Vector2 size,
        Color tint, Vector4 uv)
    {
        // Numeric identity avoids keeping a Sprite alive through a vacant slot.
        private static long _serial;
        private readonly long _token = ++_serial;
        private Transform2D _local;
        private int _address;
        private bool _translated, _sampled;

        internal void Sample(in Transform2D local)
        {
            _local = new Transform2D(local.X * size.X, local.Y * size.Y, local.Origin);
            _sampled = true;
        }

        internal void Move(Vector2 position)
        {
            _translated = true;
            _local.Origin = position;
        }

        internal void Emit(in Transform2D parent, in Color color, bool basis, bool moved, bool recolor)
        {
            plane.Add(_token, ref _address, parent, _local, color, tint, uv, basis || _sampled, moved || _translated || _sampled, recolor);
            _sampled = _translated = false;
        }
    }

    internal Layer? Track(Sprite2D sprite)
    {
        foreach (var layer in _layers)
            if (layer.Sprite == sprite) return layer;
        return null;
    }

    internal long BindingVersion { get; private set; }
    internal long PoseVersion { get; private set; }
    private Transform2D _prior;
    private bool _hasPrior;
    // Presentation is a direct child of the physical body. Reading the
    // visual's world transform primes Godot's entire invalidation walk under
    // that node on every subsequent move. Compose at the boundary instead:
    // sockets can still request their live world transform when actually used.
    internal static Transform2D ReadRoot(Node2D body, Node2D visual) =>
        visual.TopLevel ? visual.Transform : body.GlobalTransform * visual.Transform;

    internal void RecordRoot(Node2D body, Node2D visual)
    {
        if (_renderer == null || !_renderer.Blending)
        {
            _hasPrior = false;
            return;
        }
        _prior = ReadRoot(body, visual);
        _hasPrior = true;
    }

    internal Transform2D Previous(in Transform2D now) =>
        _hasPrior && now.Origin.DistanceSquaredTo(_prior.Origin) <= 96 * 96 ? _prior : now;

    internal static Transform2D Blend(in Transform2D previous, Transform2D now, float fraction)
    {
        if (fraction >= 1 || now == previous) return now;
        if (fraction <= 0) return previous;
        if (previous.X == now.X && previous.Y == now.Y)
        {
            now.Origin = previous.Origin.Lerp(now.Origin, fraction);
            return now;
        }
        return previous.InterpolateWith(now, fraction);
    }
    public void lights_changed()
    {
        _renderer?.InvalidateBindings();
        ++BindingVersion;
        ++PoseVersion;
    }
    internal readonly Composition Parts = new();
    private WarUnitBatch? _renderer;
    private int _depth;
    private HashSet<Sprite2D>? _groupedLenses;
    private bool _lensesChanged;

    // A grouped LED already lives in the sensor pass. Its parent sprite
    // can now be instanced as long as no other attachment relies on its
    // canvas layer. Material/visibility fallback restores them together.
    internal void SetGroupedLens(Sprite2D lens, bool grouped)
    {
        if (grouped)
        {
            _groupedLenses ??= new(ReferenceEqualityComparer.Instance);
            _lensesChanged |= _groupedLenses.Add(lens);
        }
        else if (_groupedLenses != null) _lensesChanged |= _groupedLenses.Remove(lens);
    }

    private void ReleaseParts()
    {
        if (_renderer == null) return;
        sync_nodes();
        _layout = null;
        Parts.Overlays = null;
        Parts.Sheet = null;
        foreach (var layer in _layers)
        {
            if (layer.Draw == null) continue;
            layer.Draw = null;
            var sprite = layer.Sprite;
            if (IsInstanceValid(sprite))
                RenderingServer.CanvasItemSetVisibilityLayer(sprite.GetCanvasItem(), sprite.VisibilityLayer);
        }
        Parts.Layers.Clear();
        _renderer = null;
    }

    public void release_draw()
    {
        if (_renderer != null)
        {
            _renderer.InvalidateBindings();
            ++BindingVersion;
        }
        ReleaseParts();
        _hasPrior = false;
    }

    private void BindDraw(WarUnitBatch batch, int depth)
    {
        ReleaseParts();
        _depth = depth;
        _lensesChanged = false;
        _renderer = batch;
        ++LayoutVersion;
        foreach (var layer in _layers)
        {
            var sprite = layer.Sprite;
            // Timed tracks are not registered in this list. Leave custom
            // shaders, attachments, painted and non-atlased art on the scene.
            if (layer.OwnDraw || !sprite.Visible || !sprite.UseParentMaterial || sprite.Material != null ||
                sprite.RegionEnabled || !sprite.Centered ||
                sprite.Offset != Vector2.Zero || sprite.Texture is not AtlasTexture atlas ||
                atlas.Atlas is not { } page || atlas.Margin != default) continue;
            int children = sprite.GetChildCount();
            if (children != 0 && (children != 1 || _groupedLenses?.Contains(sprite) != true)) continue;
            var r = atlas.Region;
            var size = r.Size / new Vector2(sprite.Hframes, sprite.Vframes);
            var offset = r.Position + size * (Vector2)sprite.FrameCoords;
            var extent = size;
            if (sprite.FlipH) { offset.X += size.X; extent.X = -size.X; }
            if (sprite.FlipV) { offset.Y += size.Y; extent.Y = -size.Y; }
            var dimensions = page.GetSize();
            offset /= dimensions;
            extent /= dimensions;
            var uv = new Vector4(offset.X, offset.Y, extent.X, extent.Y);
            var plane = batch.GetPlane(page, depth + sprite.ZIndex);
            layer.Draw = new Part(plane, size, sprite.Modulate * sprite.SelfModulate, uv);
            layer.Draw.Sample(sprite.Transform);
            Parts.Layers.Add(layer.Draw);
            RenderingServer.CanvasItemSetVisibilityLayer(sprite.GetCanvasItem(), 0);
        }
    }

    internal long LayoutVersion { get; private set; }

    internal void Capture(WarUnitBatch batch, int depth, in Color color)
    {
        if (_renderer != batch || depth != _depth || _lensesChanged) BindDraw(batch, depth);
        var sheet = SelectSheet(batch, color, depth);
        if (!ReferenceEquals(sheet, Parts.Sheet))
        {
            Parts.Sheet = sheet;
            ++LayoutVersion;
        }
    }

    // Bound once on the scene thread. The worker can update only slot
    // addresses, cached transforms and CPU buffers until the render fence.
    internal sealed class Composition
    {
        internal readonly List<Part> Layers = new();
        internal Part[]? Overlays;
        internal WarUnitBatch.InstanceBuffer? Sheet;
        internal Vector4 CellUv;
        private static long _sequence;
        private readonly long _identity = --_sequence;
        private static readonly Transform2D Tile = new(new(WarUnitBatch.Side, 0), new(0, WarUnitBatch.Side), default);
        private int _sheetAddress;
        private Transform2D _lastRoot;
        private Color _lastColor;
        private long _lastLayout = -1, _lastPose = -1;

        internal int Emit(ref WarUnitBatch.Totals totals, in Transform2D parent, in Color color,
            bool reindex, long layout, long pose)
        {
            bool rebound = layout != _lastLayout;
            bool basis = rebound || parent.X != _lastRoot.X || parent.Y != _lastRoot.Y;
            bool moved = basis || parent.Origin != _lastRoot.Origin;
            bool recolor = rebound || color != _lastColor;
            bool skip = !reindex && !moved && !recolor && _lastPose == pose;
            if (skip) ++totals.Unchanged;
            int count;
            if (Sheet != null)
            {
                count = 1 + Overlays!.Length;
                if (!skip)
                {
                    Sheet.Add(_identity, ref _sheetAddress, parent, Tile, color, Colors.White, CellUv, basis, moved, recolor);
                    foreach (var part in Overlays) part.Emit(parent, color, basis, moved, recolor);
                }
                ++totals.Baked;
                totals.Saved += Layers.Count - count;
            }
            else
            {
                count = Layers.Count;
                if (!skip)
                    foreach (var part in Layers) part.Emit(parent, color, basis, moved, recolor);
            }
            _lastRoot = parent;
            _lastColor = color;
            _lastPose = pose;
            _lastLayout = layout;
            return count;
        }
    }

    public void configure_shadows(GArray casters)
    {
        _casters.Clear();
        int count = casters.Count;
        for (int i = 0; i < count; i++)
        {
            using var entry = casters[i];
            using var caster = entry.AsGodotDictionary();
            if (caster["sprite"].AsGodotObject() is Sprite2D sprite) _casters.Add(new Caster(sprite));
        }
    }

    public int paint_shadows(Node2D canvas, Transform2D projection)
    {
        int count = 0;
        foreach (var caster in _casters)
        {
            var sprite = caster.Sprite;
            if (caster.Binding != BindingVersion)
            {
                caster.Binding = BindingVersion;
                caster.Track = Track(sprite);
                caster.Revision = -1;
            }
            // Batched layers have immutable sprite sheets and frame indices
            // until the next configure(). Leave animated or unbound casters live.
            var track = caster.Track;
            bool bound = track?.Draw != null;
            if (!bound && (!IsInstanceValid(sprite) || !sprite.Visible)) continue;
            bool reuse = bound && caster.Revision >= 0 && caster.Sheet != null;
            var texture = reuse ? caster.Sheet : sprite.Texture;
            if (texture == null) continue;
            int frame = reuse ? caster.Frame : sprite.Frame;
            if (texture != caster.Sheet || frame != caster.Frame)
            {
                caster.Frame = frame;
                caster.Sheet = texture;
                var cell = texture.GetSize() / new Vector2(sprite.Hframes, sprite.Vframes);
                caster.Rect = new Rect2(cell * -0.5f, cell);
                caster.Source = new Rect2((Vector2)sprite.FrameCoords * cell, cell);
            }
            if (!bound || caster.Revision != track!.Revision)
            {
                caster.Local = track is { Pending: true } ? track.Sample.Local : sprite.Transform;
                caster.Revision = bound ? track!.Revision : -1;
            }
            canvas.DrawSetTransformMatrix(projection * caster.Local);
            canvas.DrawTextureRectRegion(texture, caster.Rect, caster.Source, Colors.Black);
            count++;
        }
        return count;
    }
}
