using System;
using System.Numerics;

namespace Thousand;

// A presentation-only roster. These handles are NOT Sim indices. No reference
// to an authoritative grid, weapon, projectile pool or AI state is retained.
// Drain inbound packets with Push on the owner thread before calling Sample.
internal sealed class Replica
{
    private const int History = 16; // 250 ms at 60 Hz
    private const double Epsilon = 1e-9;
    private readonly record struct Frame(double Time, Vector2 Position, Vector2 Velocity,
        float Angle, int Life, bool Alive, bool Fire, bool Boost);

    private readonly Frame[] _frames;
    private readonly byte[] _head, _length;
    private readonly double _delay, _limit;
    private readonly float _jumpSquared;

    internal readonly int Count;
    internal readonly Vector2[] Pos, Vel;
    internal readonly float[] Facing;
    internal readonly bool[] Valid, Alive, Fire, Boost, Stale;
    internal long Accepted { get; private set; }
    internal long Rejected { get; private set; }

    internal Replica(int count, double delay = 0.1, double maxExtrapolation = 0.1,
        float teleportDistance = 240f)
    {
        if (count < 0 || count > 10000) throw new ArgumentOutOfRangeException(nameof(count));
        if (!double.IsFinite(delay) || delay < 0) throw new ArgumentOutOfRangeException(nameof(delay));
        if (!double.IsFinite(maxExtrapolation) || maxExtrapolation < 0)
            throw new ArgumentOutOfRangeException(nameof(maxExtrapolation));
        if (!float.IsFinite(teleportDistance) || teleportDistance <= 0)
            throw new ArgumentOutOfRangeException(nameof(teleportDistance));

        Count = count;
        _delay = delay;
        _limit = maxExtrapolation;
        _jumpSquared = teleportDistance * teleportDistance;
        _frames = new Frame[count * History];
        _head = new byte[count];
        _length = new byte[count];
        Pos = new Vector2[count];
        Vel = new Vector2[count];
        Facing = new float[count];
        Valid = new bool[count];
        Alive = new bool[count];
        Fire = new bool[count];
        Boost = new bool[count];
        Stale = new bool[count];
    }

    // stamp and Sample(now) share the sender's monotonically increasing clock,
    // in seconds. Life is an optional nondecreasing generation per slot.
    internal bool Push(int id, double stamp, Vector2 position, Vector2 velocity,
        float facing, bool fire, bool boost, bool alive = true, bool teleport = false, int life = 0)
    {
        if ((uint)id >= (uint)Count || !double.IsFinite(stamp) || !float.IsFinite(facing) ||
            !float.IsFinite(position.X) || !float.IsFinite(position.Y) ||
            !float.IsFinite(velocity.X) || !float.IsFinite(velocity.Y))
        {
            ++Rejected;
            return false;
        }

        int offset = id * History;
        bool reset = !Valid[id] || teleport || !alive;
        if (Valid[id])
        {
            ref readonly var last = ref _frames[offset + _head[id]];
            if (stamp <= last.Time || life < last.Life)
            {
                ++Rejected;
                return false;
            }
            // A late pose cannot interpolate across a death, spawn or teleport.
            reset |= life != last.Life || alive != last.Alive ||
                Vector2.DistanceSquared(last.Position, position) > _jumpSquared;
        }

        int slot = reset ? 0 : (_head[id] + 1) & (History - 1);
        _length[id] = reset ? (byte)1 : (byte)Math.Min(History, _length[id] + 1);
        _head[id] = (byte)slot;
        float yaw = MathF.IEEERemainder(facing, MathF.Tau);
        ref var frame = ref _frames[offset + slot];
        frame = new Frame(stamp, position, alive ? velocity : default, yaw, life,
            alive, alive && fire, alive && boost);
        Valid[id] = true;
        if (reset) Show(id, in frame);
        ++Accepted;
        return true;
    }

    private void Show(int i, in Frame frame)
    {
        Pos[i] = frame.Position;
        Vel[i] = frame.Velocity;
        Facing[i] = frame.Angle;
        Alive[i] = frame.Alive;
        Fire[i] = frame.Fire;
        Boost[i] = frame.Boost;
        Stale[i] = false;
    }

    private static float Wrap(float angle) =>
        angle > MathF.PI ? angle - MathF.Tau : angle < -MathF.PI ? angle + MathF.Tau : angle;

    internal void Sample(double now)
    {
        if (!double.IsFinite(now)) throw new ArgumentOutOfRangeException(nameof(now));
        double at = now - _delay;
        for (int i = 0; i < Count; ++i)
        {
            // A death snaps immediately. Do not animate or advance a wreck.
            if (!Alive[i]) continue;
            int offset = i * History;
            int slot = _head[i];
            ref readonly var last = ref _frames[offset + slot];
            double age = at - last.Time;
            if (age >= -Epsilon)
            {
                // Always integrate from the packet, never from a previous
                // extrapolated point. Once the limit is reached, freeze.
                double seconds = Math.Clamp(age, 0, _limit);
                bool stale = age > _limit + Epsilon;
                Pos[i] = last.Position + last.Velocity * (float)seconds;
                Vel[i] = stale ? default : last.Velocity;
                Facing[i] = last.Angle;
                Fire[i] = !stale && last.Fire;
                Boost[i] = !stale && last.Boost;
                Stale[i] = stale;
                continue;
            }

            int left = _length[i] - 1;
            while (left > 0)
            {
                int previous = (slot - 1) & (History - 1);
                if (_frames[offset + previous].Time <= at + Epsilon) break;
                slot = previous;
                --left;
            }
            ref readonly var b = ref _frames[offset + slot];
            if (left == 0)
            {
                // At startup / after a discontinuity the buffer has no older
                // endpoint. Hold its first position and never rewind a life.
                Show(i, in b);
                continue;
            }
            ref readonly var a = ref _frames[offset + ((slot - 1) & (History - 1))];
            float t = Math.Clamp((float)((at - a.Time) / (b.Time - a.Time)), 0, 1);
            Pos[i] = Vector2.Lerp(a.Position, b.Position, t);
            Vel[i] = Vector2.Lerp(a.Velocity, b.Velocity, t);
            Facing[i] = Wrap(a.Angle + Wrap(b.Angle - a.Angle) * t);
            Fire[i] = a.Fire;
            Boost[i] = a.Boost;
            Stale[i] = false;
        }
    }
}
