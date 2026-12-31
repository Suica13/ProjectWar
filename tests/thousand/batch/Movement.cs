using System;
using System.Numerics;
using System.Threading;

namespace Thousand;

/// <summary>
/// Flat-ground batch experiment. Predict all displacements, then read those
/// immutable predictions to resolve soft disc contacts. Each worker owns
/// its output interval. Only Sim swaps the position and velocity columns.
/// </summary>
internal sealed class Movement
{
    private const float Ignition = 20, Drain = 10, Recovery = 25, HotRecovery = 35;
    private const float Kick = 50f * (240f / 100f);
    private const int LockTicks = 6;
    private static readonly float DriveBlend = 1f - MathF.Exp(-Sim.Dt / 0.24f);
    private static readonly float BrakeBlend = 1f - MathF.Exp(-Sim.Dt / 0.32f);

    private readonly Sim _s;
    private readonly Action<int, int> _predict, _resolve;
    private readonly Vector2[] _predicted;
    private readonly byte[] _lock;
    private readonly bool[] _held;
    private float _reach;
    private long _contacts, _boostTicks, _overheatEvents;

    internal readonly bool[] Boosting, Overheated;
    internal long Contacts => _contacts;
    internal long BoostTicks => _boostTicks;
    internal long OverheatEvents => _overheatEvents;

    internal Movement(Sim s)
    {
        _s = s;
        _predicted = new Vector2[s.Count];
        _lock = new byte[s.Count];
        _held = new bool[s.Count];
        Boosting = new bool[s.Count];
        Overheated = new bool[s.Count];
        _predict = Predict;
        _resolve = Resolve;
    }

    internal void Step()
    {
        _s.For(_s.Count, _predict);
        // The grid indexes old positions. Include the largest neighbour
        // radius plus its actual displacement, even during a boost impulse.
        var extent = Vector2.Zero;
        for (int i = 0; i < _s.Count; i++)
            extent = Vector2.Max(extent, Vector2.Abs(_predicted[i] - _s.Pos[i]) + new Vector2(_s.Radius[i]));
        _reach = MathF.Max(extent.X, extent.Y);
        _s.For(_s.Count, _resolve);
    }

    private void Predict(int first, int last)
    {
        var s = _s;
        int boosted = 0, exhausted = 0;
        for (int i = first; i < last; i++)
        {
            if (i == s.External)
            {
                _predicted[i] = s.Pos[i];
                s.NextVel[i] = s.Vel[i];
                continue;
            }
            if (s.Hp[i] <= 0)
            {
                _predicted[i] = s.Pos[i];
                s.NextVel[i] = Vector2.Zero;
                Boosting[i] = _held[i] = Overheated[i] = false;
                _lock[i] = 0;
                continue;
            }

            ref readonly var spec = ref s.Specs[i];
            bool stunned = s.Stun[i] > 0;
            bool pressed = s.Boost[i];
            if (_lock[i] > 0) _lock[i]--;
            bool start = pressed && !_held[i] && !stunned && !Overheated[i] && _lock[i] == 0 && spec.FuelMax > 0;
            _held[i] = pressed;
            bool active = start || (Boosting[i] && pressed && !stunned);
            float fuel = s.Fuel[i];
            if (active)
            {
                fuel -= (start ? Ignition : 0f) + Drain * Sim.Dt;
                if (fuel <= 0)
                {
                    fuel = 0;
                    active = false;
                    Overheated[i] = true;
                    exhausted++;
                    _lock[i] = LockTicks;
                }
                else boosted++;
            }
            else
            {
                if (Boosting[i]) _lock[i] = LockTicks;
                fuel = MathF.Min(spec.FuelMax, fuel + (Overheated[i] ? HotRecovery : Recovery) * Sim.Dt);
                if (fuel >= spec.FuelMax) Overheated[i] = false;
            }
            s.Fuel[i] = fuel;
            Boosting[i] = active;

            float facing = s.Facing[i];
            var aim = s.Aim[i];
            if (!stunned && aim.LengthSquared() > 0.001f)
            {
                float difference = MathF.Atan2(aim.Y, aim.X) - facing;
                if (difference > MathF.PI) difference -= MathF.Tau;
                else if (difference < -MathF.PI) difference += MathF.Tau;
                float turn = spec.Turn * Sim.Dt;
                facing += Math.Clamp(difference, -turn, turn);
                if (facing > MathF.PI) facing -= MathF.Tau;
                else if (facing < -MathF.PI) facing += MathF.Tau;
                s.Facing[i] = facing;
            }

            var move = stunned ? Vector2.Zero : s.Move[i];
            float magnitude = move.LengthSquared();
            if (magnitude > 1f) move /= MathF.Sqrt(magnitude);
            else if (active && magnitude < 1e-10f)
                move = new Vector2(MathF.Cos(facing), MathF.Sin(facing));
            bool driving = magnitude > 0.001f || active;
            float speed = active ? spec.Speed : spec.Walk;
            var velocity = Vector2.Lerp(s.Vel[i], move * speed, driving ? DriveBlend : BrakeBlend);
            if (start && active)
            {
                var heading = Vector2.Normalize(move);
                velocity += heading * MathF.Max(0f, speed + Kick - Vector2.Dot(velocity, heading));
            }
            if (!driving && velocity.LengthSquared() < 0.25f) velocity = Vector2.Zero;
            s.NextVel[i] = velocity;
            _predicted[i] = s.Pos[i] + velocity * Sim.Dt;
        }
        if (boosted != 0) Interlocked.Add(ref _boostTicks, boosted);
        if (exhausted != 0) Interlocked.Add(ref _overheatEvents, exhausted);
    }

    private void Resolve(int first, int last)
    {
        var s = _s;
        int pairs = 0;
        for (int i = first; i < last; i++)
        {
            var center = _predicted[i];
            if (i == s.External || s.Hp[i] <= 0)
            {
                s.NextPos[i] = center;
                continue;
            }
            float radius = s.Radius[i];
            var span = new Vector2(radius + _reach);
            var shift = Vector2.Zero;
            var impulse = Vector2.Zero;
            int hits = 0;
            foreach (int j in s.Grid.Query(center - span, center + span))
            {
                if (j == i || s.Hp[j] <= 0) continue;
                var separation = center - _predicted[j];
                float d2 = separation.LengthSquared();
                float gap = radius + s.Radius[j];
                if (d2 >= gap * gap) continue;
                float distance = MathF.Sqrt(d2);
                // Coincident spawns get opposite, repeatable push vectors.
                var normal = distance > 1e-5f ? separation / distance
                    : (((i ^ j) & 1) != 0 ? Vector2.UnitX : Vector2.UnitY) * (i < j ? 1 : -1);
                shift += normal * (0.5f * (gap - distance));
                // Cancel only closing normal velocity. Preserve tangential
                // travel. Read neighbours from snapshot columns exclusively.
                var relative = separation - (s.Pos[i] - s.Pos[j]);
                float closing = Vector2.Dot(relative, normal);
                if (closing < 0f) impulse -= normal * (closing * (0.5f / Sim.Dt));
                if (i < j) pairs++;
                hits++;
            }
            var velocity = s.NextVel[i];
            if (hits != 0)
            {
                // Dampen a pile-up without launching the centre unit.
                float weight = 1f / MathF.Sqrt(hits);
                float length2 = shift.LengthSquared();
                if (length2 > radius * radius * 0.25f)
                    weight = MathF.Min(weight, 0.5f * radius / MathF.Sqrt(length2));
                center += shift * weight;
                velocity += impulse / hits;
            }
            if (s.Cover != null) center = s.Cover.Slide(s.Pos[i],center,radius);
            var bounded = Vector2.Clamp(center, s.Min, s.Max);
            if (bounded.X != center.X) velocity.X = 0;
            if (bounded.Y != center.Y) velocity.Y = 0;
            s.NextPos[i] = bounded;
            s.NextVel[i] = velocity;
        }
        if (pairs != 0) Interlocked.Add(ref _contacts, pairs);
    }
}
