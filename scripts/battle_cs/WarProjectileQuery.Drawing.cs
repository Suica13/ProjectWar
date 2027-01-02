using Godot;
using System;

namespace ProjectWar.Battle;

public partial class WarProjectileQuery
{
    // Sprite metadata stays out of the physics cache. A matching generation
    // is required even when the next round immediately reuses the same slot.
    private readonly record struct Sprite(long Generation, Vector2 Size, Vector2 Muzzle,
        double Forward, double Rotation, double Spin, float Radius, float Alpha, float Tracer, bool CastsShadow);
    private Sprite[] _art = [];
    private static readonly Vector2 NoShadow = new(float.PositiveInfinity, float.PositiveInfinity);
    public long painted_flights { get; private set; }

    public void bind_sprite(int slot, Vector2 size, Vector2 muzzle, double forward,
        double rotation, double spin, float radius, float alpha, float tracer, bool castsShadow)
    {
        if (_art.Length < _live.Length) Array.Resize(ref _art, _live.Length);
        _art[slot] = new Sprite(_live[slot].Generation, size, muzzle, forward, rotation, spin,
            radius, alpha, tracer, castsShadow);
    }

    // Return the first non-resident draw. Don't readjust physics order mid-step:
    // compaction is shared with the next emission batch and occurs only at draw.
    public int paint_flights(Node2D canvas, WarTrailBuffer trails, Texture2D sheet,
        Rect2 viewport, Vector2 sun, int first, int count, bool shadows)
    {
        Compact();
        if (_ordered != count) return first;
        int i = first;
        for (; i < count; ++i)
        {
            int slot = _order[i];
            if ((uint)slot >= (uint)_art.Length) break;
            ref readonly Round shot = ref _live[slot];
            ref readonly Sprite art = ref _art[slot];
            if (!shot.Active || art.Generation != shot.Generation) break;
            // Match the script's order of float vector and double scalar
            // operations, including sub-pixel offsets and underwater edges.
            var direction = shot.Direction;
            Vector2 point = shot.Start + direction * (float)art.Forward * 2.6f
                - new Vector2(0, (float)shot.Elevation);
            if (!viewport.Grow(art.Radius).HasPoint(point)) continue;
            float angle = (float)(direction.Angle() + Math.PI * 0.5 +
                (art.Rotation + art.Spin * shot.Age) * (Math.PI / 180.0));
            float height = (float)(shot.Start.Y + direction.Y * art.Forward * 2.6 - point.Y);
            trails.QueueRound(point, direction, angle, height, art.Size, art.Alpha, art.Tracer,
                shadows && art.CastsShadow && !shot.Space ? shot.Start : NoShadow, art.Muzzle, sun);
            ++painted_flights;
        }
        if (i > first) trails.FlushRounds(canvas, sheet);
        return i;
    }
}
