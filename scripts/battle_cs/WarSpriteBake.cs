using Godot;
using System;
using System.Buffers;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;

namespace ProjectWar.Battle;

/// <summary>Composes an immutable pose without reading scene nodes or GPU textures.</summary>
internal static class WarSpriteBake
{
    internal readonly record struct Slice(byte[] Pixels, int Width, int Height,
        Rect2 Region, Color Tint, Transform2D Local);

    // Compose transactionally: a rejected pose must not damage the previous
    // occupant of an atlas slot. Only touch this cell and each part's bounds.
    internal static bool Compose(ReadOnlySpan<Slice> layers, byte[] rgba, int pitch, int x, int y, int size)
    {
        if (layers.IsEmpty || rgba == null || !BitConverter.IsLittleEndian ||
            size <= 0 || pitch < size || x < 0 || y < 0 || x > pitch - size ||
            ((long)y + size - 1) * pitch + x + size > rgba.Length / 4) return false;

        int count = size * size;
        uint[] scratch = ArrayPool<uint>.Shared.Rent(count);
        try
        {
            var cell = scratch.AsSpan(0, count);
            cell.Clear();
            foreach (ref readonly var layer in layers)
                if (!Paint(in layer, cell, size)) return false;
            var page = MemoryMarshal.Cast<byte, uint>(rgba.AsSpan());
            for (int row = 0; row < size; ++row)
                cell.Slice(row * size, size).CopyTo(page.Slice((y + row) * pitch + x, size));
            return true;
        }
        finally { ArrayPool<uint>.Shared.Return(scratch); }
    }

    private static bool Paint(in Slice layer, Span<uint> cell, int size)
    {
        if (layer.Pixels == null || layer.Width <= 0 || layer.Height <= 0 ||
            (long)layer.Width * layer.Height > layer.Pixels.Length / 4) return false;
        var tint = layer.Tint;
        if (!float.IsFinite(tint.R) || !float.IsFinite(tint.G) ||
            !float.IsFinite(tint.B) || !float.IsFinite(tint.A)) return false;
        if (tint.A <= 0) return true;
        bool white = tint == Colors.White;

        var r = layer.Region;
        if (!r.Position.IsFinite() || !r.Size.IsFinite()) return false;
        double w = Math.Abs(r.Size.X), h = Math.Abs(r.Size.Y);
        double left = Math.Min(r.Position.X, (double)r.Position.X + r.Size.X);
        double top = Math.Min(r.Position.Y, (double)r.Position.Y + r.Size.Y);
        if (w <= 0 || h <= 0 || left < 0 || top < 0 ||
            left + w > layer.Width || top + h > layer.Height) return false;
        int xMin = (int)left, xMax = (int)Math.Ceiling(left + w) - 1;
        int yMin = (int)top, yMax = (int)Math.Ceiling(top + h) - 1;
        bool flipX = r.Size.X < 0, flipY = r.Size.Y < 0;

        var t = layer.Local;
        if (!t.X.IsFinite() || !t.Y.IsFinite() || !t.Origin.IsFinite()) return false;
        double xx = t.X.X, xy = t.Y.X, yx = t.X.Y, yy = t.Y.Y;
        double det = xx * yy - xy * yx;
        if (Math.Abs(det) < 1e-12) return false;
        double cx = size * 0.5 + t.Origin.X, cy = size * 0.5 + t.Origin.Y;
        double sx = (Math.Abs(xx) * w + Math.Abs(xy) * h) * 0.5;
        double sy = (Math.Abs(yx) * w + Math.Abs(yy) * h) * 0.5;
        // Permit transparent padding outside the cell. Limit pathological
        // transforms before casting bounds to indices or starting a long scan.
        if (cx - sx < -size || cy - sy < -size || cx + sx > size * 2.0 || cy + sy > size * 2.0)
            return false;
        int x0 = (int)Math.Floor(cx - sx), x1 = (int)Math.Ceiling(cx + sx);
        int y0 = (int)Math.Floor(cy - sy), y1 = (int)Math.Ceiling(cy + sy);
        double du = yy / det, dv = -yx / det;
        double ru = -xy / det, rv = xx / det;
        ReadOnlySpan<uint> source = MemoryMarshal.Cast<byte, uint>(layer.Pixels.AsSpan());
        // Sample destination pixel centers through the inverse affine map.
        // The signed region maps atlas flips independently of negative scales.
        for (int row = y0; row < y1; ++row)
        {
            double dy = row + 0.5 - cy;
            double u0 = dy * ru + w * 0.5;
            double v0 = dy * rv + h * 0.5;
            for (int col = x0; col < x1; ++col)
            {
                double dx = col + 0.5 - cx;
                double u = u0 + dx * du, v = v0 + dx * dv;
                if (u < 0 || u >= w || v < 0 || v >= h) continue;
                // Reversed half-open regions include their far edge on the
                // right. Odd-sized sprites often land exactly on a texel edge.
                int px = flipX ? (int)Math.Ceiling(r.Position.X - u) - 1 : (int)(r.Position.X + u);
                int py = flipY ? (int)Math.Ceiling(r.Position.Y - v) - 1 : (int)(r.Position.Y + v);
                px = Math.Clamp(px, xMin, xMax);
                py = Math.Clamp(py, yMin, yMax);
                uint color = source[py * layer.Width + px];
                if ((color >> 24) == 0) continue;
                if (!white)
                {
                    color = Shade(color, tint);
                    if ((color >> 24) == 0) continue;
                }
                if ((uint)row >= size || (uint)col >= size) return false;
                ref uint dst = ref cell[row * size + col];
                dst = (color >> 24) == 255 || dst == 0 ? color : Over(color, dst);
            }
        }
        return true;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static uint Scale(uint channel, float gain) =>
        (uint)Math.Clamp((channel & 255) * gain + 0.5f, 0, 255);

    private static uint Shade(uint color, Color tint) =>
        Scale(color, tint.R) | Scale(color >> 8, tint.G) << 8 |
        Scale(color >> 16, tint.B) << 16 | Scale(color >> 24, tint.A) << 24;

    // The shared page stores straight alpha, so weight both RGB contributions
    // by their coverage and unpremultiply exactly once per overlapping pixel.
    private static uint Over(uint src, uint dst)
    {
        uint a = src >> 24;
        uint front = a * 255, back = (dst >> 24) * (255 - a);
        uint sum = front + back, half = sum >> 1;
        uint r = ((src & 255) * front + (dst & 255) * back + half) / sum;
        uint g = ((src >> 8 & 255) * front + (dst >> 8 & 255) * back + half) / sum;
        uint b = ((src >> 16 & 255) * front + (dst >> 16 & 255) * back + half) / sum;
        return r | g << 8 | b << 16 | ((sum + 127) / 255) << 24;
    }
}
