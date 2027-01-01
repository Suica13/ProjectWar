using Godot;
using System;
using System.Diagnostics;

namespace ProjectWar.Battle;

/// <summary>Battle-local disc positions and terrain cells. A simulation turn
/// seals the physical poses, builds the index and certifies safe envelopes.
/// Corrections update the same index in order. Only a genuinely close pair
/// requires a live collision layer check during publication.</summary>
internal sealed class ContactField
{
    internal interface ILayers
    {
        uint Mask { get; }
        float Margin { get; }
        uint Layer(int owner);
    }

    private const float MaxTravel = 12f;
    private int _count;
    private float _delta;
    private Circle[] _circles = [];
    internal long Accepted, Outliers, OnWorker, Commits, MaskReads, GapRejects, LayerRejects;
    private long _elapsed, _inline;
    private int _owner;
    internal bool Pending;
    internal readonly Action PrepareIndex;
    internal ContactField() => PrepareIndex = Prepare;
    internal double[] Statistics() => [OnWorker, _inline, _elapsed * 1e3 / Stopwatch.Frequency, 0];

    private const int Cell = 128;
    private const float Margin = 2;
    private int _columns, _rows;
    private int[] _heads = [];
    private byte[] _terrain = [];
    private bool _hasTerrain;
    private int _width, _height;
    private float _tile, _largest;
    // Keep reference types out of the neighbour loop. The first half holds
    // physical poses from the sync point, the second holds committed poses.
    private struct Circle
    {
        public Vector2 Center;
        public float Radius;
        public int Next;
    }
    private enum Sweep : byte { Uncertain, Clear }
    internal struct Motion
    {
        internal Vector2 End, Velocity;
        internal ulong Frame;
        internal int Cell;
        internal float Travel;
        internal bool Finished, Committed;
    }

    internal Motion[] Poses = [];
    private Sweep[] _proof = [];
    private ulong[] _invalid = [];
    private bool _planned;
    private ulong _frame, _generation;

    internal void Configure(byte[] terrain, int width, float tile)
    {
        _largest = 0;
        _terrain = terrain;
        _hasTerrain = terrain.AsSpan().IndexOfAnyExcept((byte)0) >= 0;
        _width = width;
        _height = terrain.Length / width;
        _tile = tile;
        _columns = (int)Math.Ceiling(_width * tile / Cell);
        _rows = (int)Math.Ceiling(_height * tile / Cell);
        _heads = new int[_columns * _rows];
        _invalid = new ulong[_heads.Length];
        Array.Fill(_heads, -1);
    }

    internal void Register(int id, int capacity, float radius)
    {
        if (capacity > Poses.Length)
        {
            Array.Resize(ref _circles, capacity * 2);
            Array.Resize(ref Poses, capacity);
            Array.Resize(ref _proof, capacity);
        }
        Poses[id] = default;
        _circles[id] = new Circle { Radius = radius };
        _largest = Math.Max(_largest, radius);
    }

    internal void Capture(int i, Vector2 p) => _circles[i].Center = p;

    internal void Seal(int count, ulong frame, float delta)
    {
        _owner = System.Environment.CurrentManagedThreadId;
        _count = count;
        _frame = frame;
        _delta = delta;
        Pending = true;
    }

    internal void Prepare()
    {
        if (!Pending) return;
        long started = Stopwatch.GetTimestamp();
        ++_generation;
        Array.Fill(_heads, -1);
        _planned = _count >= 64;
        for (int i = 0; i < _count; i++)
        {
            ref var motion = ref Poses[i];
            motion.Committed = false;
            motion.Travel = Math.Clamp(motion.Velocity.Length() * _delta + 1f, 1f, MaxTravel);
            Index(i, _circles[i].Center);
        }
        if (_planned) PrepareProofs();
        if (_owner == System.Environment.CurrentManagedThreadId) ++_inline;
        else ++OnWorker;
        _elapsed += Stopwatch.GetTimestamp() - started;
        Pending = false;
    }

    private void Index(int index, Vector2 center)
    {
        int x = Math.Clamp((int)(center.X / Cell), 0, _columns - 1);
        int y = Math.Clamp((int)(center.Y / Cell), 0, _rows - 1);
        int cell = y * _columns + x;
        _circles[index].Center = center;
        _circles[index].Next = _heads[cell];
        _heads[cell] = index;
    }

    // The physical pose and the new landing both block the next actors.
    internal void Commit(int id, Vector2 position)
    {
        ref var motion = ref Poses[id];
        if (motion.Committed)
        {
            if (motion.End == position) return;
            // An extra sector correction replaces the landing, while the
            // original sync pose stays indexed for the rest of the turn.
            if (motion.End != _circles[id].Center) RemoveLanding(id + _count, motion.End);
        }
        motion.Committed = true;
        motion.End = position;
        motion.Finished = true;
        motion.Frame = _frame;
        if (position == _circles[id].Center) return;
        if (_planned && position.DistanceSquaredTo(_circles[id].Center) > motion.Travel * motion.Travel)
            InvalidateArrival(position, _circles[id].Radius);
        int index = id + _count;
        _circles[index].Radius = _circles[id].Radius;
        Index(index, position);
        Commits++;
    }

    private void RemoveLanding(int index, Vector2 center)
    {
        int x = Math.Clamp((int)(center.X / Cell), 0, _columns - 1);
        int y = Math.Clamp((int)(center.Y / Cell), 0, _rows - 1);
        ref var link = ref _heads[y * _columns + x];
        while (link >= 0 && link != index) link = ref _circles[link].Next;
        if (link == index) link = _circles[index].Next;
    }

    private void PrepareProofs()
    {
        for (int i = 0; i < _count; ++i)
        {
            Vector2 p = _circles[i].Center;
            Poses[i].Cell = Math.Clamp((int)(p.Y / Cell), 0, _rows - 1) * _columns +
                              Math.Clamp((int)(p.X / Cell), 0, _columns - 1);
            _proof[i] = Probe(i, p);
        }
    }

    private Sweep Probe(int id, Vector2 p)
    {
        float radius = _circles[id].Radius + Margin;
        float expanded = radius + Poses[id].Travel + 0.125f;
        float left = p.X - expanded, right = p.X + expanded;
        float top = p.Y - expanded, bottom = p.Y + expanded;
        if (!(left >= 0 && top >= 0 && right < _width * _tile && bottom < _height * _tile) ||
            (_hasTerrain && TerrainOverlap(left, right, top, bottom, expanded))) return Sweep.Uncertain;
        float reach = expanded + _largest + MaxTravel;
        int x0 = Math.Max(0, (int)((p.X - reach) / Cell));
        int x1 = Math.Min(_columns - 1, (int)((p.X + reach) / Cell));
        int y0 = Math.Max(0, (int)((p.Y - reach) / Cell));
        int y1 = Math.Min(_rows - 1, (int)((p.Y + reach) / Cell));
        for (int y = y0; y <= y1; ++y)
        for (int x = x0; x <= x1; ++x)
        for (int j = _heads[y * _columns + x]; j >= 0; j = _circles[j].Next)
        {
            if (j == id) continue;
            ref readonly var other = ref _circles[j];
            float gap = expanded + other.Radius + Poses[j].Travel;
            if (p.DistanceSquaredTo(other.Center) <= gap * gap) return Sweep.Uncertain;
        }
        return Sweep.Clear;
    }

    private void InvalidateArrival(Vector2 p, float radius)
    {
        ++Outliers;
        float reach = radius + _largest + MaxTravel + Margin + 0.125f;
        int x0 = Math.Max(0, (int)((p.X - reach) / Cell));
        int x1 = Math.Min(_columns - 1, (int)((p.X + reach) / Cell));
        int y0 = Math.Max(0, (int)((p.Y - reach) / Cell));
        int y1 = Math.Min(_rows - 1, (int)((p.Y + reach) / Cell));
        for (int y = y0; y <= y1; ++y)
        for (int x = x0; x <= x1; ++x)
            _invalid[y * _columns + x] = _generation;
    }

    private bool TerrainOverlap(float left, float right, float top, float bottom, float radius)
    {
        int x0 = (int)(left / _tile), x1 = (int)(right / _tile);
        int y0 = (int)(top / _tile), y1 = (int)(bottom / _tile);
        for (int y = y0; y <= y1; y++)
            for (int x = x0; x <= x1; x++)
            {
                if (_terrain[y * _width + x] == 0) continue;
                // Cell corners outside even the rounded box around the
                // motion cannot touch the actual swept disc.
                float dx = Math.Max(0, Math.Max(left + radius - (x + 1) * _tile, x * _tile - (right - radius)));
                float dy = Math.Max(0, Math.Max(top + radius - (y + 1) * _tile, y * _tile - (bottom - radius)));
                if (dx * dx + dy * dy <= radius * radius) return true;
            }
        return false;
    }

    private bool NearCircle<T>(int id, T layers, Vector2 start, Vector2 end,
        float left, float right, float top, float bottom, float radius, uint? mask) where T : struct, ILayers
    {
        int x0 = Math.Max(0, (int)((left - _largest) / Cell));
        int x1 = Math.Min(_columns - 1, (int)((right + _largest) / Cell));
        int y0 = Math.Max(0, (int)((top - _largest) / Cell));
        int y1 = Math.Min(_rows - 1, (int)((bottom + _largest) / Cell));
        Vector2 motion = end - start;
        float lengthSquared = motion.LengthSquared();
        float margin = -1;
        for (int y = y0; y <= y1; y++)
        for (int x = x0; x <= x1; x++)
        {
            for (int i = _heads[y * _columns + x]; i >= 0; i = _circles[i].Next)
            {
                if (i == id || i == id + _count) continue;
                ref readonly var other = ref _circles[i];
                Vector2 p = other.Center;
                float r = other.Radius;
                if (p.X + r < left || p.X - r > right ||
                    p.Y + r < top || p.Y - r > bottom) continue;
                // Exact capsule against a circle with a conservative margin.
                // Stationary overlaps must still reach the engine's recovery.
                Vector2 offset = p - start;
                float t = lengthSquared == 0 ? 0 : Math.Clamp(offset.Dot(motion) / lengthSquared, 0, 1);
                float distance = (offset - motion * t).LengthSquared();
                if (distance > (radius + r) * (radius + r)) continue;

                // The broad margin also covers terrain rasterization. For
                // circle pairs, use the mover's live recovery margin plus a
                // rounding cushion. No touching pair is integrated here.
                float contact = _circles[id].Radius + r;
                if (distance > contact * contact)
                {
                    if (margin < 0) margin = layers.Margin + 0.125f;
                    float reach = contact + margin;
                    if (distance > reach * reach)
                    {
                        ++GapRejects;
                        continue;
                    }
                }
                if (!mask.HasValue)
                {
                    mask = layers.Mask;
                    ++MaskReads;
                    if (mask.Value == 0) return false;
                }
                // Flight/landing and deployment can change both ends of
                // this pair inside a tick. Never cache layer bits per frame.
                int owner = i < _count ? i : i - _count;
                if ((mask.Value & layers.Layer(owner)) != 0) return true;
                ++LayerRejects;
            }
        }
        return false;
    }

    internal bool Clear<T>(int id, Vector2 start, Vector2 end, T layers) where T : struct, ILayers
    {
        if (start != _circles[id].Center) return false;
        ref var motion = ref Poses[id];
        if (_planned)
        {
            if (_proof[id] == Sweep.Clear && (end - start).LengthSquared() <= motion.Travel * motion.Travel &&
                _invalid[motion.Cell] != _generation)
            {
                Accepted++;
                return true;
            }
        }
        float radius = _circles[id].Radius + Margin;
        float left = Math.Min(start.X, end.X) - radius, right = Math.Max(start.X, end.X) + radius;
        float top = Math.Min(start.Y, end.Y) - radius, bottom = Math.Max(start.Y, end.Y) + radius;
        if (!(left >= 0 && top >= 0 && right < _width * _tile && bottom < _height * _tile))
            return false;
        // Query the live mask only if something is actually close. Flight,
        // boarding and deployment can all change it inside a roster step.
        uint? mask = null;
        if (_hasTerrain && TerrainOverlap(left, right, top, bottom, radius))
        {
            mask = layers.Mask;
            MaskReads++;
            if ((mask.Value & 1) != 0) return false;
        }
        return mask == 0 || !NearCircle(id, layers, start, end, left, right, top, bottom, radius, mask);
    }
}
