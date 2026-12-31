using System;
using System.Numerics;
using System.Runtime.CompilerServices;

namespace Thousand;

// Counting sort into flat rows. A query sees each ID once, with stable ID order
// inside each cell regardless of the number of workers running the next phase.
internal sealed class Grid
{
    private const float Scale = 1f / 128;
    private readonly int width, height;
    private readonly int[] ids, cellOf, start;
    private readonly Vector2 origin;

    internal Grid(int capacity, Vector2 min, Vector2 max)
    {
        origin = min;
        width = 1 + (int)((max.X - min.X) * Scale);
        height = 1 + (int)((max.Y - min.Y) * Scale);
        ids = new int[capacity];
        cellOf = new int[capacity];
        start = new int[width * height + 1];
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private int Col(float x) => Math.Clamp((int)((x - origin.X) * Scale), 0, width - 1);
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private int Row(float y) => Math.Clamp((int)((y - origin.Y) * Scale), 0, height - 1);

    internal void Rebuild(Vector2[] positions)
    {
        Array.Clear(start);
        for (int i = 0; i < positions.Length; ++i)
        {
            var p = positions[i];
            int cell = Row(p.Y) * width + Col(p.X);
            cellOf[i] = cell;
            ++start[cell];
        }
        for (int i = 1; i < start.Length; ++i) start[i] += start[i - 1];
        for (int i = positions.Length - 1; i >= 0; --i) ids[--start[cellOf[i]]] = i;
    }

    internal Candidates Query(Vector2 min, Vector2 max) =>
        new(this, Col(min.X), Row(min.Y), Col(max.X), Row(max.Y));

    internal struct Candidates
    {
        private readonly Grid grid;
        private readonly int span, last;
        private int cell, index, end;

        internal Candidates(Grid grid, int left, int top, int right, int bottom)
        {
            this.grid = grid;
            cell = top * grid.width + left;
            span = right - left + 1;
            last = bottom * grid.width + left;
            index = grid.start[cell] - 1;
            end = grid.start[cell + span];
        }

        public readonly Candidates GetEnumerator() => this;
        public readonly int Current => grid.ids[index];
        [MethodImpl(MethodImplOptions.AggressiveInlining)]
        public bool MoveNext()
        {
            if (++index < end) return true;
            while ((cell += grid.width) <= last)
            {
                index = grid.start[cell];
                end = grid.start[cell + span];
                if (index < end) return true;
            }
            return false;
        }
    }
}
