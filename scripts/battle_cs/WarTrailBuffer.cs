using Godot;
using System;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

/// <summary>Fixed capacity, stable emission order for overlapping transparent trails.</summary>
public partial class WarTrailBuffer : RefCounted
{
    private const int Capacity = 1600;
    private struct Segment
    {
        public Vector2 Start, End;
        public Rect2 Bounds, Rect;
        public double Life, Duration, Alpha;
        public float Angle;
        public string Path;
    }

    private readonly Segment[] _segments = new Segment[Capacity];
    private readonly int[] _order = new int[Capacity];
    private readonly System.Collections.Generic.Dictionary<string, Texture2D> _sheets = new();
    private static readonly Variant Lifetime = "lifetime", Alpha = "alpha", Width = "width", Texture = "texture";
    private static readonly StringName TextureMethod = "texture";
    private int _count;

    public WarTrailBuffer()
    {
        for (int i = 0; i < Capacity; i++) _order[i] = i;
    }

    public void clear() => _count = 0;
    public int size() => _count;
    public bool is_empty() => _count == 0;
    public Vector2 start_at(int index) => (uint)index < _count ? _segments[_order[index]].Start : Vector2.Zero;

    private readonly record struct Style(double Life, double Alpha, float Width, string Path);
    private readonly System.Collections.Generic.List<Style> _styles = new();

    private static Style ReadStyle(GDictionary data)
    {
        double duration = data.TryGetValue(Lifetime, out var life) ? life.AsDouble() : 0.1;
        double alpha = data.TryGetValue(Alpha, out var opacity) ? opacity.AsDouble() : 0.5;
        float width = data.TryGetValue(Width, out var size) ? size.AsSingle() : 5;
        string path = data.TryGetValue(Texture, out var texture) ? texture.AsString() : "";
        texture.Dispose();
        return new Style(duration, alpha, width, path);
    }

    // Indexed by style, not by projectile or weapon. Immutable copies do not
    // retain the mutable shot dictionaries or alter the shared weapon data.
    public int style_index(GDictionary data)
    {
        var style = ReadStyle(data);
        int index = _styles.IndexOf(style);
        if (index >= 0) return index;
        _styles.Add(style);
        return _styles.Count - 1;
    }

    public void emit(Vector2 start, Vector2 end, GDictionary data) => Add(start, end, ReadStyle(data));

    public void emit_batch(Vector2[] points, int[] indices)
    {
        int count = Math.Min(points.Length / 2, indices.Length);
        for (int i = 0; i < count && _count < Capacity; i++)
        {
            int index = indices[i];
            if ((uint)index < _styles.Count) Add(points[i * 2], points[i * 2 + 1], _styles[index]);
        }
    }

    private void Add(Vector2 start, Vector2 end, Style style)
    {
        Vector2 direction = end - start;
        if (_count == Capacity || direction.LengthSquared() < 0.1f) return;
        ref var segment = ref _segments[_order[_count++]];
        segment.Start = start;
        segment.End = end;
        segment.Bounds = new Rect2(start, Vector2.Zero).Expand(end).Grow(1);
        segment.Life = style.Life;
        segment.Duration = Math.Max(0.001, segment.Life);
        segment.Alpha = style.Alpha;
        segment.Path = style.Path;
        if (segment.Path.Length > 0)
        {
            float width = style.Width;
            segment.Angle = direction.Angle();
            segment.Rect = new Rect2(0, -width / 2, direction.Length(), width);
        }
    }

    public void step(double delta)
    {
        int kept = 0;
        for (int i = 0; i < _count; i++)
        {
            int slot = _order[i];
            ref var segment = ref _segments[slot];
            segment.Life -= delta;
            if (segment.Life <= 0) continue;
            _order[i] = _order[kept];
            _order[kept++] = slot;
        }
        _count = kept;
    }

    public void paint(Node2D canvas, Rect2 bounds)
    {
        bool transformed = false;
        for (int i = 0; i < _count; i++)
        {
            ref readonly var s = ref _segments[_order[i]];
            if (!bounds.Intersects(s.Bounds)) continue;
            float opacity = (float)(s.Alpha * s.Life / s.Duration);
            if (s.Path.Length == 0)
            {
                if (transformed) canvas.DrawSetTransform(Vector2.Zero);
                transformed = false;
                canvas.DrawLine(s.Start, s.End, new Color(0.85f, 0.9f, 0.75f, opacity), 2, true);
                continue;
            }
            if (!_sheets.TryGetValue(s.Path, out var texture))
            {
                if (canvas.Call(TextureMethod, s.Path).AsGodotObject() is not Texture2D sheet) continue;
                _sheets.Add(s.Path, texture = sheet);
            }
            transformed = true;
            canvas.DrawSetTransform(s.Start, s.Angle);
            canvas.DrawTextureRect(texture, s.Rect, false, new Color(1, 1, 1, opacity));
        }
    }
}
