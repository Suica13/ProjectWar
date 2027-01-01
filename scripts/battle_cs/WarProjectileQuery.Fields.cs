using System;
using Godot;

namespace ProjectWar.Battle;

public partial class WarProjectileQuery
{
    // The clock batch consumes values only. Physics rays, line of sight and
    // damage are resolved afterwards, in reverse creation order as before.
    private sealed class FieldFrame
    {
        internal readonly record struct Zone(double Age, double Next, double End, double Gap, bool Live,
            bool Burst, bool Pack, int Segments, double Fuse);
        internal Zone[] Zones = [];
        internal double[] Output = [];
        internal double Delta, Spacing, Fade;
        internal bool Host;
        internal int Count;

        internal void Tick()
        {
            for (int i = 0; i < Count; i++)
            {
                ref readonly var z = ref Zones[i];
                double age = z.Age + Delta, next = z.Next, until = z.End, stride = z.Gap;
                bool chain = z.Segments != 0;
                bool pulse = Host && (chain || z.Live && !z.Burst && !z.Pack);
                if (chain)
                {
                    until = z.Fuse + Spacing * (z.Segments - 0.5);
                    stride = Spacing;
                }
                int due = 0;
                if (pulse)
                {
                    // Accumulate exactly the same rounded deadlines on large frames.
                    while (next < until && next <= age)
                    {
                        next += stride;
                        ++due;
                    }
                }
                int offset = i * 5;
                Output[offset] = age;
                Output[offset + 1] = next;
                Output[offset + 2] = due;
                Output[offset + 3] = chain
                    ? Math.Round((z.Next - z.Fuse) / Spacing, MidpointRounding.AwayFromZero)
                    : z.Next + stride;
                bool expired = chain ? age >= z.Fuse + Spacing * z.Segments + Fade
                    : !z.Live || age >= (z.Burst ? 0.35 : z.End);
                Output[offset + 4] = expired ? 1 : 0;
            }
        }
    }

    private readonly FieldFrame _fields = new();
    private Action? _fieldTick;
    public void begin_fields(int count, double delta, bool host, double spacing, double fade)
    {
        if (count > _fields.Zones.Length)
        {
            int capacity = Math.Max(8, Math.Max(_fields.Zones.Length * 2, count));
            _fields.Zones = new FieldFrame.Zone[capacity];
            _fields.Output = new double[capacity * 5];
        }
        _fields.Delta = delta;
        _fields.Host = host;
        _fields.Spacing = spacing;
        _fields.Fade = fade;
        _fields.Count = 0;
    }

    public void queue_field(double age, double next, double duration, double interval, bool live,
        bool burst, bool pack, bool cable, int segments, double fuse)
    {
        _fields.Zones[_fields.Count++] = new(age, next, Math.Max(0.1, duration), FieldInterval(interval),
            live, burst, pack, cable ? Math.Clamp(segments, 2, 16) : 0, Math.Max(0.25, fuse));
    }

    public double[] evaluate_fields()
    {
        Action tick = _fieldTick ??= _fields.Tick;
        if (_worker == null) tick();
        else _worker.Run(tick);
        return _fields.Output;
    }

    private static double FieldInterval(double interval) => Math.Max(0.1, interval);

    public double first_pulse(bool host, bool pack, double delay, double next, double interval)
        => host && !pack && delay <= 0 && next <= 0 ? next + FieldInterval(interval) : next;

    public Vector2[] cable_path(Vector2 origin, Vector2 axis, double spacing, int count, int segments)
    {
        float length = (float)(spacing * Math.Clamp(count, 2, 16));
        Vector2[] path = new Vector2[1 + (segments < 0 ? 32 : Math.Clamp(segments, 1, 32))];
        path[0] = origin;
        for (int i = 1; i < path.Length; i++)
        {
            double t = i / 32d;
            path[i] = origin + axis * length * (float)t + axis.Orthogonal() * length * 0.16f *
                (float)Math.Sin(t * Math.Tau * 0.92) * (float)Math.Sin(t * Math.PI);
        }
        return path;
    }

    public bool pack_ready(WarUnitState actor, bool carrying) =>
        !carrying && actor.hp > 0 && actor.stun_remaining <= 0 && !actor.awaiting_deployment &&
        actor.parked_by < 0 && actor.entry_remaining <= 0 && actor.exit_remaining <= 0 &&
        actor.emergency_return_remaining < 0 && !actor.is_airborne();

    public bool field_contact(WarUnitState actor, int team, bool ground, Vector2 center, double reach)
        => actor.team != team && actor.hp > 0 && !actor.awaiting_deployment &&
            (!ground || !actor.is_airborne()) && center.DistanceSquaredTo(actor.Body.Position) <= reach * reach;

    public bool field_reveal(WarUnitState target, bool sonar, Vector2 center, double radius)
        => (!sonar || target.over_water || target.submerged) && center.DistanceTo(target.Body.Position) <= radius;

    public double field_transmission(Vector2 start, Vector2 end, Vector2 center, double radius,
        double multiplier, double current)
        => EmplacementFrame.Closest(center, start, end).DistanceTo(center) <= radius
            ? Math.Min(current, Math.Clamp(multiplier, 0, 1)) : current;
}
