using System;
using Godot;

namespace ProjectWar.Battle;

// Guns and shells are separate ordered passes. A muzzle event can append a
// new round which must advance on the very tick it was fired. No node handles,
// scene collections or callbacks are accessible from either worker job.
internal sealed class EmplacementFrame
{
    internal readonly record struct Track(Vector2 Point, Vector2 Velocity, int Team, bool Present, bool Entry, bool Protected);
    internal readonly record struct Mount(Vector2 Center, Vector2 Offset, double Scale, double Speed,
        double Range, double Interval, double Yaw, double Rest, double Wait, double Scan,
        int Team, int Volley, bool Missile, bool Interceptor, Track Target);
    internal readonly record struct Shell(Vector2 Start, Vector2 Direction, double Age, double Left,
        double Speed, double Tracking, double Turn, int Team, Track Target, bool Jammed);

    internal double Delta;
    internal bool Authority;
    internal Mount[] Guns = [];
    internal Shell[] Rounds = [];
    internal int Count;
    internal double[] Output = [];
    internal const int MountSize = 8, ShellSize = 6;

    internal void Ensure(int count, bool mounts)
    {
        Count = 0;
        if (mounts)
        {
            if (Guns.Length < count) Array.Resize(ref Guns, Math.Max(8, count * 2));
        }
        else if (Rounds.Length < count) Array.Resize(ref Rounds, Math.Max(16, count * 2));
        int needed = count * (mounts ? MountSize : ShellSize);
        if (Output.Length < needed) Output = new double[Math.Max(64, needed * 2)];
    }

    internal static Vector2 Tip(Vector2 point, Vector2 offset, double bearing, double scale) =>
        point + offset.Rotated((float)bearing) * (float)scale;

    internal void Traverse()
    {
        for (int i = 0; i < Count; ++i)
        {
            ref readonly var g = ref Guns[i];
            var row = Output.AsSpan(i * MountSize, MountSize);
            row[0] = Math.Max(0, g.Wait - Delta);
            row[1] = g.Scan - Delta <= 0 ? 0.15 : g.Scan - Delta;
            row[2] = g.Yaw;
            row[3] = 0;
            if (g.Interceptor) continue;
            bool valid = g.Target.Present && g.Target.Team != g.Team && !g.Target.Entry && !g.Target.Protected &&
                g.Target.Point.DistanceSquaredTo(g.Center) <= g.Range * g.Range;
            double bearing = g.Rest;
            if (valid)
            {
                var lead = g.Target.Point + g.Target.Velocity * (float)(g.Center.DistanceTo(g.Target.Point) / g.Speed);
                bearing = g.Center.AngleToPoint(lead);
            }
            double yaw = Mathf.RotateToward(g.Yaw, bearing, Delta * Math.PI * 1.5);
            row[2] = yaw;
            if (!Authority || !valid || row[0] > 0.00001 || Math.Abs(Mathf.AngleDifference(yaw, bearing)) > 0.06) continue;
            var origin = Tip(g.Center, g.Offset, yaw, g.Scale);
            int volley = g.Missile ? (g.Volley + 1) % 4 : g.Volley;
            row[3] = 1;
            row[4] = origin.X;
            row[5] = origin.Y;
            row[6] = g.Missile && volley == 0 ? 5.0 : g.Interval;
            row[7] = volley;
        }
    }

    internal void Travel()
    {
        for (int i = Count - 1; i >= 0; --i)
            Advance(in Rounds[i], Delta, Output.AsSpan(i * ShellSize, ShellSize));
    }

    internal static void Advance(in Shell s, double delta, Span<double> row)
    {
        bool track = s.Target.Present && s.Target.Team != s.Team && s.Age < s.Tracking && !s.Jammed;
        var direction = track ? Vector2.FromAngle((float)Mathf.RotateToward(s.Direction.Angle(),
            s.Start.AngleToPoint(s.Target.Point), s.Turn * delta)) : s.Direction;
        double travel = Math.Min(s.Left, s.Speed * delta);
        var point = s.Start + direction * (float)travel;
        row[0] = point.X;
        row[1] = point.Y;
        row[2] = direction.X;
        row[3] = direction.Y;
        row[4] = s.Left - travel;
        row[5] = track ? 1 : 0;
    }

    internal static Vector2 Closest(Vector2 at, Vector2 start, Vector2 end)
    {
        var span = end - start;
        float squared = span.LengthSquared();
        if (squared < 1e-20f) return start;
        float t = span.Dot(at - start) / squared;
        return t <= 0 ? start : t >= 1 ? end : start + span * t;
    }
}

public partial class WarProjectileQuery
{
    private readonly EmplacementFrame _defense = new();
    private Action? _traverse, _travel;
    private readonly double[] _interceptAt = new double[3];

    private static EmplacementFrame.Track Track(WarUnitState? actor, bool lead)
    {
        if (actor == null || actor.hp <= 0 || actor.awaiting_deployment) return default;
        return new(actor.Body.Position, lead ? actor.Body.Velocity : default, actor.team,
            true, actor.entry_remaining > 0, actor.invulnerable > 0);
    }

    public void begin_defense(int count, double delta, bool mounts, bool authority)
    {
        _defense.Delta = delta;
        _defense.Authority = authority;
        _defense.Ensure(count, mounts);
    }

    public void queue_mount(Vector2 center, Vector2 offset, double scale, double speed, double range,
        double interval, double yaw, double rest, double wait, double scan,
        int team, int volley, bool missile, bool interceptor, WarUnitState? target)
    {
        _defense.Guns[_defense.Count++] = new(center, offset, scale, speed, range, interval, yaw,
            rest, wait, scan, team, volley, missile, interceptor, Track(target, true));
    }

    public void queue_tower_shot(Vector2 start, Vector2 direction, double age, double left,
        double speed, double tracking, double turn, int team, WarUnitState? target, bool jammed)
    {
        _defense.Rounds[_defense.Count++] = new(start, direction, age, left, speed, tracking,
            turn, team, Track(target, false), jammed);
    }

    public double[] evaluate_defense(bool mounts)
    {
        if (_defense.Count == 0) return _defense.Output;
        Action job = mounts ? (_traverse ??= _defense.Traverse) : (_travel ??= _defense.Travel);
        if (_worker == null) job();
        else _worker.Run(job);
        return _defense.Output;
    }

    // Re-sample a guided target following damage earlier in the same ordered
    // volley. A destroyed or detached unit no longer steers the next missile.
    public double[] verify_guide(int index, WarUnitState? actor)
    {
        ref readonly var shell = ref _defense.Rounds[index];
        var updated = shell with { Target = Track(actor, false) };
        EmplacementFrame.Advance(in updated, _defense.Delta, _sample);
        return _sample;
    }

    public Vector2 turret_tip(Vector2 center, Vector2 offset, double bearing) =>
        EmplacementFrame.Tip(center, offset, bearing, 1);

    public Vector2 turret_contact(WarUnitState actor, int team, Vector2 start, Vector2 end)
    {
        event_shield = false;
        if (actor.team == team || actor.hp <= 0 || actor.awaiting_deployment || actor.entry_remaining > 0) return Vector2.Inf;
        Vector2 center = actor.Body.Position;
        Vector2 point = EmplacementFrame.Closest(center, start, end);
        double squared = point.DistanceSquaredTo(center);
        if (squared > 14400) return Vector2.Inf;
        if (actor.shield_hp > 0 && _resolver != null)
            event_shield = _resolver.Call(ShieldRay, actor.Body, start, end, false).AsDouble() <= 1;
        return event_shield || squared <= actor.hit_radius_squared ? point : Vector2.Inf;
    }

    public double turret_splash(WarUnitState actor, int team, Vector2 point, double radius)
    {
        if (actor.team == team || actor.hp <= 0 || actor.awaiting_deployment || actor.entry_remaining > 0) return 0;
        double distance = actor.Body.Position.DistanceTo(point);
        if (distance > radius) return 0;
        return 1 - 0.5 * Mathf.SmoothStep(radius * 0.5, radius, distance);
    }

    public double[] intercept_arc(Vector2 center, double radius, Vector2 from, Vector2 to, Vector2 fromVisual,
        double elevation, int team, int attacker, bool online, double hp, double wait)
    {
        if (team == attacker || !online || hp <= 0 || wait > 0) return [];
        Vector2 nearest = EmplacementFrame.Closest(center, from, to);
        if (nearest.DistanceSquaredTo(center) > radius * radius) return [];
        double ratio = Math.Clamp(from.DistanceTo(nearest) / Math.Max(0.001, from.DistanceTo(to)), 0, 1);
        var hit = fromVisual.Lerp(to - new Vector2(0, (float)elevation), (float)ratio);
        _interceptAt[0] = hit.X;
        _interceptAt[1] = hit.Y;
        _interceptAt[2] = center.AngleToPoint(hit);
        return _interceptAt;
    }
}
