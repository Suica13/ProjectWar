using Godot;
using System;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

/// <summary>Fixed capacity, stable emission order for overlapping transparent trails.</summary>
public partial class WarTrailBuffer : RefCounted
{
    private const int Capacity = 1600;
    private const int TextureBatchSize = 8;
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
    public int available() => Capacity - _count;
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

    // The same geometry for resident and steered rounds. Positive exhaust
    // trails start behind the sprite. Cannons use the authored nose offset.
    // Discard stale anchors rather than drawing a line across the viewport.
    public Vector2 sample_segment(Vector2 start, Vector2 end, Vector2 direction,
        double height, double offset, bool join, Vector2 anchor, double clock, int style)
    {
        Vector2 shift = direction * (float)offset;
        start += shift;
        end += shift;
        start.Y = (float)(start.Y - height);
        end.Y = (float)(end.Y - height);
        if (join && clock < 0.1 && anchor.IsFinite()) start = anchor;
        emit_indexed(start, end, style);
        return join ? end : anchor;
    }

    public void emit_indexed(Vector2 start, Vector2 end, int index)
    {
        if ((uint)index < _styles.Count) Add(start, end, _styles[index]);
    }

    public void emit_batch(Vector2[] points, int[] indices)
    {
        int count = Math.Min(points.Length / 2, indices.Length);
        for (int i = 0; i < count && _count < Capacity; i++)
            emit_indexed(points[i * 2], points[i * 2 + 1], indices[i]);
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

    // Transparent effects must retain their exact painter order. Join only
    // consecutive visible segments. A change of texture ends the current run.
    private readonly int[] _visible = new int[Capacity];
    private Vector2[] _lines = [];
    private Color[] _lineColors = [];
    private MultiMesh? _smoke;
    private float[] _instances = [];
    private readonly Quads _quads = new();
    public int trail_draws { get; private set; }
    public int visible_trails { get; private set; }
    public int round_draws { get; private set; }
    public int visible_rounds { get; private set; }

    public void begin_draw()
    {
        _quads.Clear();
        trail_draws = visible_trails = round_draws = visible_rounds = 0;
    }

    private Texture2D? Sheet(Node2D canvas, string path)
    {
        if (_sheets.TryGetValue(path, out var cached)) return cached;
        using var value = canvas.Call(TextureMethod, path);
        if (value.AsGodotObject() is not Texture2D texture) return null;
        _sheets.Add(path, texture);
        return texture;
    }

    private static float Opacity(in Segment s) => (float)(s.Alpha * s.Life / s.Duration);

    public void paint(Node2D canvas, Rect2 bounds)
    {
        int count = 0;
        for (int i = 0; i < _count; i++)
        {
            int index = _order[i];
            if (bounds.Intersects(_segments[index].Bounds)) _visible[count++] = index;
        }
        if (count == 0) return;
        visible_trails = count;
        canvas.DrawSetTransform(Vector2.Zero);
        for (int first = 0, end; first < count; first = end)
        {
            string path = _segments[_visible[first]].Path;
            end = first + 1;
            while (end < count && _segments[_visible[end]].Path == path) ++end;
            int n = end - first;
            // A short run costs more to repack than a direct command. The
            // original quad also preserves exact edge sampling for mixed art.
            if (n < (path.Length == 0 ? 4 : TextureBatchSize))
            {
                var sheet = path.Length == 0 ? null : Sheet(canvas, path);
                for (int j = first; j < end; ++j)
                {
                    ref readonly var s = ref _segments[_visible[j]];
                    if (path.Length == 0)
                        canvas.DrawLine(s.Start, s.End, new Color(0.85f, 0.9f, 0.75f, Opacity(in s)), 2, true);
                    else if (sheet != null)
                    {
                        canvas.DrawSetTransform(s.Start, s.Angle);
                        canvas.DrawTextureRect(sheet, s.Rect, false, new Color(1, 1, 1, Opacity(in s)));
                    }
                    ++trail_draws;
                }
                if (sheet != null) canvas.DrawSetTransform(Vector2.Zero);
                continue;
            }
            if (path.Length == 0)
            {
                if (_lineColors.Length < n)
                {
                    int capacity = Math.Min(Capacity, Mathf.NearestPo2(n));
                    _lines = new Vector2[capacity * 2];
                    _lineColors = new Color[capacity];
                }
                for (int j = 0; j < n; j++)
                {
                    ref readonly var s = ref _segments[_visible[first + j]];
                    _lines[j * 2] = s.Start;
                    _lines[j * 2 + 1] = s.End;
                    _lineColors[j] = new Color(0.85f, 0.9f, 0.75f, Opacity(in s));
                }
                canvas.DrawMultilineColors(_lines.AsSpan(0, n * 2), _lineColors.AsSpan(0, n), 2, true);
            }
            else
            {
                var texture = Sheet(canvas, path);
                if (texture == null) continue;
                // A canvas command references its MultiMesh until redraw.
                // Never overwrite it with a later run from the same frame.
                if (n == count) DrawInstances(canvas, texture, n);
                else
                {
                    for (int j = first; j < end; ++j)
                    {
                        ref readonly var s = ref _segments[_visible[j]];
                        Vector2 dx = s.End - s.Start;
                        Vector2 dy = new Vector2(-dx.Y, dx.X) * (s.Rect.Size.Y / s.Rect.Size.X);
                        _quads.Add(s.Start - dy * 0.5f, dx, dy, new Color(1, 1, 1, Opacity(in s)),
                            Vector2.Zero, Vector2.One);
                    }
                    _quads.Flush(canvas, texture);
                }
            }
            ++trail_draws;
        }
    }

    // A continuous smoke / tracer stream has a common texture and full UVs.
    // One buffer upload for all visible segments, no per-instance API calls.
    private void DrawInstances(Node2D canvas, Texture2D texture, int count)
    {
        _smoke ??= new MultiMesh
        {
            TransformFormat = MultiMesh.TransformFormatEnum.Transform2D,
            UseColors = true,
            Mesh = new QuadMesh { Size = Vector2.One }
        };
        if (_instances.Length < count * 12)
        {
            int capacity = Math.Min(Capacity, Mathf.NearestPo2(count));
            _instances = new float[capacity * 12];
            _smoke.InstanceCount = capacity;
        }
        for (int i = 0; i < count; ++i)
        {
            ref readonly var s = ref _segments[_visible[i]];
            Vector2 dx = s.End - s.Start;
            Vector2 dy = new Vector2(-dx.Y, dx.X) * (s.Rect.Size.Y / s.Rect.Size.X);
            Vector2 center = (s.Start + s.End) * 0.5f;
            int k = i * 12;
            _instances[k] = dx.X;
            _instances[k + 1] = -dy.X;
            _instances[k + 3] = center.X;
            _instances[k + 4] = dx.Y;
            _instances[k + 5] = -dy.Y;
            _instances[k + 7] = center.Y;
            _instances[k + 8] = _instances[k + 9] = _instances[k + 10] = 1;
            _instances[k + 11] = Opacity(in s);
        }
        _smoke.Buffer = _instances;
        _smoke.VisibleInstanceCount = count;
        canvas.DrawMultimesh(_smoke, texture);
    }

    // MG_1 is a single 10x74 sheet. Its opaque white texel at (4,8)
    // lets solid shadow and tracer quads share the exact sprite draw.
    // Keep them interleaved with the bodies, even for crossing projectiles.
    private static readonly Vector2 White = new(4.5f / 10f, 8.5f / 74f);
    private static readonly Color Tracer = new(1, 232f / 255f, 170f / 255f);
    private void AddRound(Vector2 point, Vector2 direction, float angle, Vector2 size,
        float visible, Color tint, float tracer, Vector2 shadow, float opacity)
    {
        ++visible_rounds;
        if (opacity > 0)
        {
            Vector2 half = direction * Math.Clamp(size.Y * 0.32f, 3, 16);
            Vector2 width = new Vector2(-direction.Y, direction.X) * Math.Clamp(size.X * 0.55f, 2, 9);
            _quads.Add(shadow - half - width * 0.5f, half * 2, width,
                new Color(0.02f, 0.04f, 0.065f, opacity), White, White);
        }
        Vector2 x = Vector2.FromAngle(angle), y = new(-x.Y, x.X);
        if (tracer > 0)
            _quads.Add(point - x * 2, x * 4, y * tracer, Tracer, White, White);
        if (visible > 0)
            _quads.Add(point - (x * size.X + y * size.Y) * 0.5f, x * size.X, y * visible,
                tint, Vector2.Zero, new Vector2(1, visible / size.Y));
    }

    // One transfer for an uninterrupted run, even if the MG rounds differ
    // in speed, scale, or clip length. The caller keeps night glow ordering.
    // Layout: centre, direction, (angle,height), size, (opacity,tracer),
    // shadow origin or INF for space, muzzle or INF if no clipping.
    private const int RoundStride = 7;
    private static readonly Color Underwater = new(0.58f, 0.84f, 0.92f, 0.73f);

    public void draw_rounds(Node2D canvas, Texture2D sheet, Vector2[] stream, Vector2 sun)
    {
        for (int i = 0; i + RoundStride <= stream.Length; i += RoundStride)
            QueueRound(stream[i], stream[i + 1], stream[i + 2].X, stream[i + 2].Y, stream[i + 3],
                stream[i + 4].X, stream[i + 4].Y, stream[i + 5], stream[i + 6], sun);
        FlushRounds(canvas, sheet);
    }

    // Mixed/scripted shots and resident shots share all clipping, tint,
    // altitude projection, ordering and mesh submission decisions.
    internal void QueueRound(Vector2 point, Vector2 direction, float angle, float height, Vector2 size,
        float alpha, float tracer, Vector2 origin, Vector2 muzzle, Vector2 sun)
    {
        float visible = size.Y;
        if (muzzle.IsFinite())
            visible = Math.Clamp((point - muzzle).Dot(direction) + size.Y * 0.5f, 0f, size.Y);
        var tint = new Color(1, 1, 1, alpha);
        if (height < 0)
            tint *= Colors.White.Lerp(Underwater, Math.Min(1, -height / 15f));
        bool shadow = height >= 0 && origin.IsFinite();
        AddRound(point, direction, angle, size, visible, tint, tracer,
            shadow ? origin + sun * (7f + height * 0.45f) : default,
            shadow ? 0.32f / (1 + height * 0.009f) : 0f);
    }

    internal void FlushRounds(Node2D canvas, Texture2D sheet)
    {
        canvas.DrawSetTransform(Vector2.Zero);
        if (_quads.Flush(canvas, sheet)) ++round_draws;
    }

    // Clipped bullets, their solid strokes and interleaved texture runs
    // require different UVs. Submit a single indexed command per run.
    private sealed class Quads
    {
        private Vector2[] _points = [], _uv = [];
        private Color[] _colors = [];
        private int[] _indices = [];
        private int _count;

        public void Clear() => _count = 0;

        private void Grow()
        {
            int old = _points.Length;
            int size = Math.Max(64, old * 2);
            Array.Resize(ref _points, size);
            Array.Resize(ref _uv, size);
            Array.Resize(ref _colors, size);
            Array.Resize(ref _indices, size / 4 * 6);
            for (int i = old, j = old / 4 * 6; i < size; i += 4)
            {
                _indices[j++] = i;
                _indices[j++] = i + 1;
                _indices[j++] = i + 2;
                _indices[j++] = i;
                _indices[j++] = i + 2;
                _indices[j++] = i + 3;
            }
        }

        public void Add(Vector2 origin, Vector2 x, Vector2 y, Color tint, Vector2 min, Vector2 max)
        {
            if (_count == _points.Length) Grow();
            int i = _count;
            _points[i] = origin;
            _points[i + 1] = origin + x;
            _points[i + 2] = origin + x + y;
            _points[i + 3] = origin + y;
            _uv[i] = min;
            _uv[i + 1] = new Vector2(max.X, min.Y);
            _uv[i + 2] = max;
            _uv[i + 3] = new Vector2(min.X, max.Y);
            _colors[i] = _colors[i + 1] = _colors[i + 2] = _colors[i + 3] = tint;
            _count += 4;
        }

        public bool Flush(Node2D canvas, Texture2D sheet)
        {
            if (_count == 0) return false;
            RenderingServer.CanvasItemAddTriangleArray(canvas.GetCanvasItem(), _indices.AsSpan(0, _count / 4 * 6),
                _points.AsSpan(0, _count), _colors.AsSpan(0, _count), _uv.AsSpan(0, _count),
                ReadOnlySpan<int>.Empty, ReadOnlySpan<float>.Empty, sheet.GetRid(), -1);
            _count = 0;
            return true;
        }
    }

    // Reference renderer for side-by-side capture with --individual-draw.
    public void paint_individual(Node2D canvas, Rect2 bounds)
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
            var texture = Sheet(canvas, s.Path);
            if (texture == null) continue;
            transformed = true;
            canvas.DrawSetTransform(s.Start, s.Angle);
            canvas.DrawTextureRect(texture, s.Rect, false, new Color(1, 1, 1, opacity));
        }
    }
}
