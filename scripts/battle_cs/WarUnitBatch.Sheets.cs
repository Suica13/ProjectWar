using Godot;
using System;
using System.Collections.Generic;

namespace ProjectWar.Battle;

// A sheet is an immutable rendering of the common, uninterrupted layers
// below the first live attachment. The original pose (including sockets)
// is always authoritative, even when a single quad can draw the whole body.
public partial class WarUnitBatch
{
    internal const int Side = 64, Across = 16, Width = Side * Across;
    private const int MaxPages = 4;
    private readonly List<WarLayerBatch.Strip> _strips = new();
    private readonly List<ImageTexture> _pages = new();
    private byte[]? _pixels;
    private int _next;
    private bool _sealed;
    private readonly bool _enabled = !Array.Exists(OS.GetCmdlineUserArgs(), x => x == "--no-baked-bodies");
    internal bool UseSheets;
    public int baked_cells { get; private set; }
    public long total_baked_draws { get; internal set; }
    public int baked_draws { get; internal set; }
    public int saved_parts { get; internal set; }
    public int baked_pages => _pages.Count;
    internal bool CanStage => _enabled && !_sealed;

    internal WarLayerBatch.Strip Share(WarLayerBatch.Stamp[] parts, long animation)
    {
        foreach (var entry in _strips)
            if (entry.Animation == animation && parts.AsSpan().SequenceEqual(entry.Parts))
                return entry;
        var strip = new WarLayerBatch.Strip(parts, animation);
        _strips.Add(strip);
        return strip;
    }

    internal readonly record struct Cell(int Page, Vector4 UV);
    internal bool Bake(ReadOnlySpan<WarSpriteBake.Slice> layers, out Cell cell)
    {
        cell = default;
        if (_sealed || _pages.Count >= MaxPages) return false;
        _pixels ??= new byte[Width * Width * 4];
        int x = (_next % Across) * Side, y = (_next / Across) * Side;
        if (!WarSpriteBake.Compose(layers, _pixels, Width, x, y, Side)) return false;
        const float uv = 1f / Across;
        cell = new(_pages.Count, new((float)x / Width, (float)y / Width, uv, uv));
        ++baked_cells;
        if (++_next == Across * Across) Upload();
        return true;
    }

    private void Upload()
    {
        if (_next > 0)
        {
            using var image = Image.CreateFromData(Width, Width, false, Image.Format.Rgba8, _pixels!);
            _pages.Add(ImageTexture.CreateFromImage(image));
        }
        _pixels = null;
        _next = 0;
    }

    public void finish_baking()
    {
        if (_sealed) return;
        Upload();
        _sealed = true;
    }

    internal Plane SheetPlane(int page, int z) => GetPlane(_pages[page], z);
    internal bool Published => _sealed;
}

public partial class WarLayerBatch
{
    private static readonly StringName SourcePixels = "_war_rgba";
    internal readonly record struct Stamp(Bone Joint, AtlasTexture Art, int Z, Color Tint, bool FlipX, bool FlipY);
    internal sealed class Strip(Stamp[] parts, long animation)
    {
        internal readonly Stamp[] Parts = parts;
        internal readonly long Animation = animation;
        internal readonly Dictionary<long, WarUnitBatch.Cell> Cells = new();
        internal WarSpriteBake.Slice[]? Sources;
        internal int Visits;
    }

    private Strip? _strip;
    private WarUnitBatch? _book;
    private Layer[] _members = [];
    private Part[]? _overlays;
    private long _frameKey;
    private static long _sequence;
    private readonly long _identity = --_sequence;
    private static readonly Transform2D Tile = new(new(WarUnitBatch.Side, 0), new(0, WarUnitBatch.Side), default);

    // Only prepare repeated rigs. Sort stably by the original canvas Z,
    // retaining the original order of parts with equal depth.
    public bool stage_body(WarUnitBatch book, long animation)
    {
        if (!book.CanStage || _layers.Count < 4) return false;
        if (_book == book && _strip != null) return _strip.Sources != null;
        int cutoff = int.MaxValue;
        var list = new List<(Layer Layer, Stamp Stamp)>(_layers.Count);
        foreach (var layer in _layers)
        {
            var sprite = layer.Sprite;
            int z = sprite.ZIndex;
            if (layer.Socket || layer.Bone.Index < 0 || sprite.GetChildCount() != 0 ||
                !sprite.Visible || !sprite.Centered || !sprite.UseParentMaterial ||
                sprite.Material != null || sprite.Offset != Vector2.Zero || sprite.RegionEnabled ||
                sprite.Hframes != 1 || sprite.Vframes != 1 ||
                sprite.Texture is not AtlasTexture art || art.Margin != default || !art.HasMeta(SourcePixels))
            {
                cutoff = Math.Min(cutoff, z);
                continue;
            }
            int j = list.Count;
            while (j > 0 && list[j-1].Stamp.Z > z) --j;
            list.Insert(j, (layer, new(layer.Bone, art, z, sprite.Modulate * sprite.SelfModulate, sprite.FlipH, sprite.FlipV)));
        }
        int n = list.Count;
        while (n > 0 && list[n-1].Stamp.Z >= cutoff) --n;
        if (n < 4) return false;
        var stamps = new Stamp[n];
        _members = new Layer[n];
        for (int j = 0; j < n; j++) (_members[j], stamps[j]) = list[j];
        _book = book;
        _strip = book.Share(stamps, animation);
        _overlays = null;
        if (++_strip.Visits != 2) return false;
        var sources = _strip.Sources = new WarSpriteBake.Slice[n];
        for (int j = 0; j < n; j++)
        {
            var item = stamps[j];
            using var pixels = item.Art.GetMeta(SourcePixels);
            int w = item.Art.GetWidth(), h = item.Art.GetHeight();
            var rect = new Rect2(item.FlipX ? w : 0, item.FlipY ? h : 0, item.FlipX ? -w : w, item.FlipY ? -h : h);
            sources[j] = new(pixels.AsByteArray(), w, h, rect, item.Tint, default);
        }
        return true;
    }

    public void bake_body(long key, double[] pose)
    {
        if (_strip?.Sources is not { } layers || _book == null || _strip.Cells.ContainsKey(key)) return;
        for (int j = 0; j < layers.Length; ++j)
        {
            var bone = _strip.Parts[j].Joint;
            if (bone.Index + 3 >= pose.Length) return;
            layers[j] = layers[j] with { Local = bone.Solve(pose).Local };
        }
        if (_book.Bake(layers, out var cell)) _strip.Cells.Add(key, cell);
    }

    public void finish_body()
    {
        if (_strip != null) _strip.Sources = null;
    }

    private Part[] LiveParts()
    {
        // Executed once per rebind, never once per frame. A different skin,
        // missing limb or an interleaved attachment invalidates the composite.
        var stamps = _strip!.Parts;
        for (int j = 0; j < _members.Length; ++j)
        {
            var member = _members[j];
            if (member.Draw == null) return _parts.ToArray();
            var s = member.Sprite;
            ref readonly var stamp = ref stamps[j];
            if (s.Texture != stamp.Art || s.ZIndex != stamp.Z || s.FlipH != stamp.FlipX ||
                s.FlipV != stamp.FlipY || s.Hframes != 1 || s.Vframes != 1 ||
                s.Modulate * s.SelfModulate != stamp.Tint) return _parts.ToArray();
        }
        var live = new List<Part>(_parts.Count - _members.Length);
        foreach (var layer in _layers)
        {
            if (Array.IndexOf(_members, layer) >= 0) continue;
            if (layer.Sprite.ZIndex <= stamps[^1].Z) return _parts.ToArray();
            if (layer.Draw != null) live.Add(layer.Draw);
        }
        return live.ToArray();
    }

    private bool DrawSheet(WarUnitBatch batch, Transform2D root, Color color, int depth,
        bool basis, bool moved, bool recolor, out int count)
    {
        count = 0;
        if (!_distant || !batch.UseSheets || _book != batch || !batch.Published ||
            color.A != 1 || _strip == null || !_strip.Cells.TryGetValue(_frameKey, out var cell))
            return false;
        _overlays ??= LiveParts();
        if (_overlays.Length == _parts.Count) return false;
        var plane = batch.SheetPlane(cell.Page, depth + _strip.Parts[^1].Z);
        plane.Add(_identity, root, Tile, color, Colors.White, cell.UV, basis, moved, recolor);
        foreach (var part in _overlays) part.Emit(root, color, basis, moved, recolor);
        ++batch.total_baked_draws;
        count = 1 + _overlays.Length;
        ++batch.baked_draws;
        batch.saved_parts += _parts.Count - count;
        return true;
    }
}
