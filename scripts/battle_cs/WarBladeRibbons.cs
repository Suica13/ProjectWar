using Godot;
using System;
using System.Collections.Generic;
using GDict = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

/// <summary>
/// The attack, pose and blade selection remain authoritative. This renderer
/// samples their world-space edges and submits one contiguous triangle batch.
/// All buffers belong to the battle. A pooled strip never retains a unit.
/// </summary>
public partial class WarBladeRibbons : RefCounted
{
    private const int PoolLimit = 128;
    private const int Rows = 56; // longest life is 54 samples plus one interpolated pair
    private const int Charged = 3;

    // The scene's records dictionary exposes the same diagnostic fields as
    // script strips. Copies are produced only when inspected, never on draw.
    public partial class Strip : RefCounted
    {
        internal string Key = "";
        internal int Start, Count, Width, Kind;
        internal Vector2 A, B;
        internal double Duration, Code;
        internal Color Tint;
        internal readonly double[] Times = new double[Rows];
        internal readonly float[] Weights = new float[Rows];
        internal Vector2[] Vertices = [], Uvs = [];
        internal Color[] Colors = [];
        public double life => Duration;
        public int stride => Width;
        public int profile => Kind;
        public double[] samples => Times.AsSpan(Start, Count).ToArray();
        public float[] weights => Weights.AsSpan(Start, Count).ToArray();
        public Vector2[] points => Vertices.AsSpan(Start * Width, Count * Width).ToArray();

        internal void Begin(string key, int width, int kind, double duration, Color tint)
        {
            Key = key;
            Start = Count = 0;
            Width = width;
            Kind = kind;
            Duration = duration;
            Code = 2 * Math.Round(duration * 100, MidpointRounding.AwayFromZero);
            Tint = tint.Lerp(ColorsWhite, 0.08f);
            Tint.R = MathF.Floor(Tint.R * 255) / 255;
            Tint.G = MathF.Floor(Tint.G * 255) / 255;
            Tint.B = MathF.Floor(Tint.B * 255) / 255;
            if (Vertices.Length < Rows * width)
            {
                Vertices = new Vector2[Rows * width];
                Uvs = new Vector2[Rows * width];
                Colors = new Color[Rows * width];
            }
        }

        internal void Reserve()
        {
            if (Start + Count <= Rows - 2) return;
            // A custom high-rate animation may add more samples than the
            // normal expiry window. Keep the most recent arc in that case.
            if (Count > Rows - 2)
            {
                Start += Count - (Rows - 2);
                Count = Rows - 2;
            }
            Array.Copy(Times, Start, Times, 0, Count);
            Array.Copy(Weights, Start, Weights, 0, Count);
            int source = Start * Width, n = Count * Width;
            Array.Copy(Vertices, source, Vertices, 0, n);
            Array.Copy(Uvs, source, Uvs, 0, n);
            Array.Copy(Colors, source, Colors, 0, n);
            Start = 0;
        }

        internal int Add(double time, float weight)
        {
            int row = Start + Count++;
            Times[row] = time;
            Weights[row] = weight;
            float t = (float)(Code + Math.Min(1.99999, time % 2));
            int first = row * Width;
            Color c = new(Tint, weight);
            for (int j = 0; j < Width; j++)
            {
                Colors[first+j] = c;
                Uvs[first+j] = new Vector2(t, (float)(2 * Kind + (double)j / (Width - 1)));
            }
            return first;
        }

        internal void Curve(int offset)
        {
            // The previous sample must have a predecessor before we interpolate.
            for (int j = 0; j < Width; j++)
            {
                int n = offset + j;
                var previous = Vertices[n - Width * 2];
                var current = Vertices[n];
                var left = previous - Vertices[n - Width * 3];
                var right = current - previous;
                Vector2 bend = default;
                if (left.Dot(right) > 0 && left.LengthSquared() > 0.01)
                    bend = (left.Normalized() * right.Length() - right) * 0.125f;
                Vertices[n - Width] = (previous + current) * 0.5f + bend;
            }
        }
    }

    private static readonly Color ColorsWhite = Godot.Colors.White;
    private readonly List<Strip> _active = new();
    private readonly Stack<Strip> _pool = new();
    private readonly Dictionary<string, Strip> _byKey = new();
    private GDict _records = null!;
    private Vector2[] _vertices = [], _uvs = [];
    private Color[] _colors = [];
    private int[] _indices = [];

    public void bind(GDict records) => _records = records;

    private void Retire(Strip r)
    {
        _byKey.Remove(r.Key);
        r.Key = "";
        r.Count = r.Start = 0;
        if (_pool.Count < PoolLimit) _pool.Push(r);
    }

    private void CheckReset()
    {
        if (_active.Count == 0 || _records.Count != 0) return;
        foreach (var r in _active) Retire(r);
        _active.Clear();
    }

    public void sample_edge(string key, double clock, Vector2 a, Vector2 b, Color tint,
        double lifeTime, Vector2[] curve, int kind, Vector2 extension)
    {
        CheckReset();
        int width = Math.Max(2, curve.Length);
        a += extension;
        bool fresh = !_byKey.TryGetValue(key, out var r);
        if (r == null)
        {
            r = _pool.TryPop(out var reused) ? reused : new Strip();
            _byKey.Add(key, r);
            _active.Add(r);
            _records[key] = r;
        }
        double distance = fresh ? 0 : Math.Max(a.DistanceTo(r.A), b.DistanceTo(r.B));
        double dt = fresh ? 0 : clock - r.Times[r.Start + r.Count - 1];
        bool reset = fresh || r.Width != width || r.Kind != kind || dt > 0.1 || distance > 180;
        bool interpolate = false;
        double weight = 0;
        if (reset) r.Begin(key, width, kind, lifeTime, tint);
        else
        {
            if (distance < 0.75 || dt <= 0) return;
            r.Reserve();
            double u = Math.Clamp((distance / dt - 45) / 305, 0, 1);
            weight = 0.16 + 0.84 * (u * u * (3.0 - 2.0 * u));
            if (distance > 12 && r.Count > 1)
            {
                r.Add(clock - dt * 0.5, (float)((r.Weights[r.Start + r.Count - 1]+weight) * 0.5));
                interpolate = true;
            }
        }
        r.A = a;
        r.B = b;
        int n = r.Add(clock, (float)weight);
        if (curve.Length < 2)
        {
            r.Vertices[n] = a;
            r.Vertices[n + 1] = b;
        }
        else if (extension == Vector2.Zero) curve.CopyTo(r.Vertices, n);
        else for (int j = 0; j < width; j++)
            r.Vertices[n+j] = curve[j] + extension * (float)(1.0 - (double)j / (width - 1));
        if (interpolate) r.Curve(n);
    }

    public void expire(double clock)
    {
        CheckReset();
        int dest = 0;
        for (int i = 0; i < _active.Count; ++i)
        {
            var r = _active[i];
            int keep = r.Kind == Charged ? 54 : 36;
            while (r.Count > 0 && (r.Count > keep || clock - r.Times[r.Start] > r.Duration))
            {
                r.Count--;
                r.Start++;
            }
            if (r.Count == 0)
            {
                _records.Remove(r.Key);
                Retire(r);
            }
            else _active[dest++] = r;
        }
        if (dest != _active.Count) _active.RemoveRange(dest, _active.Count - dest);
    }

    public int draw_batch(Rid canvas)
    {
        CheckReset();
        int points = 0, elements = 0;
        foreach (var r in _active)
        {
            if (r.Count < 2) continue;
            points += r.Count * r.Width;
            elements += (r.Count - 1) * (r.Width - 1) * 6;
        }
        if (points == 0) return 0;
        if (_vertices.Length < points)
        {
            int capacity = Math.Max(points, _vertices.Length * 2);
            _vertices = new Vector2[capacity];
            _uvs = new Vector2[capacity];
            _colors = new Color[capacity];
        }
        if (_indices.Length < elements) _indices = new int[Math.Max(elements, _indices.Length * 2)];
        int first = 0, next = 0;
        foreach (var r in _active)
        {
            if (r.Count < 2) continue;
            int width = r.Width, start = r.Start * width, count = r.Count * width;
            Array.Copy(r.Vertices, start, _vertices, first, count);
            Array.Copy(r.Uvs, start, _uvs, first, count);
            Array.Copy(r.Colors, start, _colors, first, count);
            for (int row = first; row < first + count - width; row += width)
            for (int j = row; j < row + width - 1; j++)
            {
                _indices[next++] = j;
                _indices[next++] = j + 1;
                _indices[next++] = j + width + 1;
                _indices[next++] = j;
                _indices[next++] = j + width + 1;
                _indices[next++] = j + width;
            }
            first += count;
        }
        RenderingServer.CanvasItemAddTriangleArray(canvas, _indices.AsSpan(0, elements),
            _vertices.AsSpan(0, points), _colors.AsSpan(0, points), _uvs.AsSpan(0, points),
            ReadOnlySpan<int>.Empty, ReadOnlySpan<float>.Empty, default, -1);
        return elements / 3;
    }
}
