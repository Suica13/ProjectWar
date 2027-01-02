using Godot;
using System;

namespace ProjectWar.Battle;

public partial class WarProjectileQuery
{
    private double[] _launches = new double[17];

    // X is the muzzle heading in radians, Y is its angular velocity in rad/s.
    // Keep these per emitter so concurrent beams cannot transfer momentum.
    public Vector2 stream_turn(double bearing, Vector2 muzzle, Vector2 aim,
        double rate, double previous, double age, double stop, double velocity, double rampSeconds)
    {
        double dt = Math.Clamp(age, 0, stop) - Math.Max(previous, 0);
        if (dt <= 0 || rate <= 0) return new((float)bearing, 0);
        double goal = aim == Vector2.Zero || aim == muzzle ? bearing : muzzle.AngleToPoint(aim);
        double limit = rate * (Math.PI / 180);
        if (rampSeconds <= 0) return new((float)Mathf.RotateToward(bearing, goal, limit * dt), 0);

        // Start braking when the remaining angle reaches the stopping distance.
        // Reversing the aim must coast through zero before turning the other way.
        double gap = Mathf.AngleDifference(bearing, goal);
        double acceleration = limit / rampSeconds;
        double brakeSpeed = Math.Sqrt(2 * acceleration * Math.Abs(gap));
        double desired = Math.CopySign(Math.Min(limit, brakeSpeed), gap);
        double next = Mathf.MoveToward(velocity, desired, acceleration * dt);
        double ramp = Math.Abs(next - velocity) / acceleration;
        double travel = next * dt + (velocity - next) * ramp * 0.5;
        if (Math.Abs(next) <= 2 * acceleration * dt && gap * travel >= 0 && Math.Abs(travel) >= Math.Abs(gap))
            return new((float)(bearing + gap), 0);
        return new((float)(bearing + travel), (float)next);
    }

    // A launch freezes its muzzle and direction. Interpolate *only* between
    // two fire samples. Later aiming cannot rotate already emitted pulses.
    public double[] stream_launch(int first, int ticks, double spacing, double previous, double dt,
        double age, double stop, Vector2 oldMuzzle, Vector2 muzzle, Vector2 oldOrigin,
        Vector2 origin, double oldAngle, double angle)
    {
        double until = Math.Min(age, stop);
        int count = 0;
        for (int k = first; k <= 2 * ticks; ++k)
        {
            double born = k * spacing;
            if (born > until + 0.000001) break;
            int i = count++ * 8 + 1;
            if (i + 8 > _launches.Length) Array.Resize(ref _launches, _launches.Length * 2);
            double f = previous < 0 ? 1 : Math.Clamp((born - previous) / Math.Max(dt, 0.000001), 0, 1);
            double turn = Math.Clamp((born - Math.Max(previous, 0)) / Math.Max(0.000001, until - Math.Max(previous, 0)), 0, 1);
            var launch = oldMuzzle.Lerp(muzzle, (float)f);
            var start = oldOrigin.Lerp(origin, (float)f);
            var axis = Vector2.FromAngle((float)Mathf.LerpAngle(oldAngle, angle, turn));
            _launches[i] = born;
            _launches[i + 1] = (k & 1) == 0 && k < 2 * ticks ? 1 : 0;
            _launches[i + 2] = launch.X;
            _launches[i + 3] = launch.Y;
            _launches[i + 4] = start.X;
            _launches[i + 5] = start.Y;
            _launches[i + 6] = axis.X;
            _launches[i + 7] = axis.Y;
        }
        _launches[0] = count;
        return _launches;
    }

    public double stream_contact(WarUnitState target, int team, Vector2 origin, Vector2 axis,
        double distance, double width, double best)
    {
        if (target.team == team || !target.CanTarget) return best;
        var offset = target.Body.Position - origin;
        double radius = Math.Sqrt(target.hit_radius_squared) + width * 0.5;
        double along = offset.Dot(axis), lateral = offset.Cross(axis);
        if (along < -radius - 40 || along - radius - 40 >= best || Math.Abs(lateral) > radius + 40) return best;
        event_shield = false;
        if (target.shield_hp > 0 && _resolver != null)
        {
            double hit = _resolver.Call(ShieldRay, target.Body, origin, origin + axis * (float)distance, false).AsDouble() * distance;
            if (hit <= distance && hit < best)
            {
                best = hit;
                event_shield = true;
                if (hit <= along) return best;
            }
        }
        if (Math.Abs(lateral) > radius) return best;
        double chord = Math.Sqrt(Math.Max(0, radius * radius - lateral * lateral));
        if (along + chord < 0) return best;
        double entry = Math.Max(0, along - chord);
        if (entry < best && entry <= distance)
        {
            event_shield = false;
            return entry;
        }
        return best;
    }

    public double stream_front(double age, double born, double speed, double limit) =>
        Math.Clamp((age - born) * speed, 0, limit);

    public bool stream_interrupted(WarUnitState unit, bool clash, double heading, int slot,
        int main, int auxiliary) => unit.hp <= 0 || unit.awaiting_deployment || unit.stun_remaining > 0 ||
        unit.guarding || clash || !double.IsFinite(heading) || (slot != main && slot != auxiliary);

    public double[] seeker_step(double age, double delta, double returning, double travel, int shots,
        int fired, double interval, bool authority, bool bits, bool armed, bool tracking, Vector2 owner,
        Vector2 target, double range, Vector2 pivot)
    {
        double trip = Math.Max(0.1, travel);
        bool retire = !armed;
        if (armed)
        {
            age += delta;
            if (returning >= 0) retire = age - returning >= trip;
            else if (bits && (!tracking || owner.DistanceTo(target) > range * 1.25)) returning = age;
            else
            {
                if (bits) pivot = pivot.MoveToward(target, (float)(delta * 900));
                if (authority)
                {
                    int total = Math.Clamp(shots, 1, 128);
                    while (fired < total && age >= trip + Math.Max(0.03, interval) * fired) ++fired;
                    if (fired == total)
                    {
                        if (bits) returning = age;
                        else retire = true;
                    }
                }
            }
        }
        _sample[0] = age;
        _sample[1] = returning;
        _sample[2] = pivot.X;
        _sample[3] = pivot.Y;
        _sample[4] = fired;
        _sample[5] = retire ? 1 : 0;
        return _sample;
    }

    public Vector2 seeker_position(Vector2 origin, Vector2 mount, Vector2 axis, Vector2 owner, Vector2 pivot,
        int index, int count, double travel, double age, double returning, double radius,
        bool pod, bool wired, double range)
    {
        count = Math.Clamp(count, 1, 16);
        double trip = Math.Max(0.1, travel), t = Mathf.SmoothStep(0, trip, age);
        if (pod)
            return origin.Lerp(pivot, (float)t) + axis.Orthogonal() * (float)(index - (count - 1) * 0.5) * 115 * (float)t;
        double phase = Math.Tau * index / count + axis.Angle() + Math.PI * 0.62 +
            Math.Min(age, returning >= 0 ? returning : age) * 0.6;
        float side = (index & 1) == 0 ? -1 : 1;
        Vector2 offset = Vector2.FromAngle((float)phase) * (float)radius;
        if (wired)
        {
            offset = axis.Orthogonal() * side * (float)radius * (float)(0.8 + 0.2 * Math.Sin(phase))
                - axis * (float)radius * (float)(0.45 + 0.6 * (index / 2));
            offset = owner + (pivot + offset - owner).LimitLength((float)(range * 0.9)) - pivot;
        }
        var point = mount.Lerp(pivot + offset, (float)t) + axis.Orthogonal() * (float)Math.Sin(t * Math.PI) * (float)radius * side;
        return returning >= 0 ? point.Lerp(mount, (float)Mathf.SmoothStep(0, trip, age - returning)) : point;
    }

    public Vector2 pod_axis(Vector2 axis, int number, int count, bool reverse, double spread)
    {
        int shots = Math.Clamp(count, 1, 128);
        double phase = shots <= 3 ? (double)number / Math.Max(1, shots - 1) : (0.5 + number * 0.618034) % 1.0;
        return axis.Rotated((float)((reverse ? Math.PI : 0) + spread * (Math.PI / 180) * (phase - 0.5)));
    }
}
