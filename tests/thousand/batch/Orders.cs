using System;
using System.Numerics;
using System.Threading;

namespace Thousand;

// One scheduling cohort per tick. Workers own only their unit indices.
// Positions, velocities, HP, grid membership and specs are stable during each pass.
internal sealed class Orders
{
    private const int Cadence = 5;
    private const float Epsilon = 1e-6f;
    private const float AimDot = 0.9961947f; // five degrees
    private readonly Sim _s;
    private readonly Action<int, int> _think, _trigger;
    private readonly int[] _burst;
    private readonly float[] _spacing;
    private int _phase;
    private int _anchorA, _anchorB;
    internal long Decisions, Requests, Reloads;

    internal Orders(Sim s)
    {
        _s = s;
        _think = ThinkRows;
        _trigger = TriggerRows;
        _burst = new int[s.Count];
        _spacing = new float[s.Count];
    }

    internal void Think()
    {
        var s = _s;
        _phase = s.Tick % Cadence;
        // A distant enemy gives isolated units a rally direction without a
        // full-map scan per unit. Neither anchor is a fire authorization.
        _anchorA = _anchorB = -1;
        for (int i = 0; i < s.Count; ++i)
        {
            if (s.Hp[i] <= 0) continue;
            if (_anchorA < 0) _anchorA = i;
            else if (s.Team[i] != s.Team[_anchorA]) { _anchorB = i; break; }
        }
        s.For(s.Count, _think);
    }

    private void ThinkRows(int start, int end)
    {
        var s = _s;
        int decisions = 0;
        for (int i = start + (_phase + Cadence - start % Cadence) % Cadence; i < end; i += Cadence)
        {
            if (s.Manual[i] || s.Hp[i] <= 0) continue;
            ++decisions;
            ref readonly var gun = ref s.Specs[i];
            Vector2 origin = s.Pos[i];
            int team = s.Team[i];
            int current = s.Target[i];
            float reach = MathF.Max(1f, gun.Range);
            float best = reach * reach;
            int target = -1;
            // Retain a target unless a closer one beats it by about 10%.
            if ((uint)current < (uint)s.Count && s.Team[current] != team && s.Hp[current] > 0)
            {
                float d2 = Vector2.DistanceSquared(origin, s.Pos[current]);
                if (d2 <= best) { best = d2 * 0.81f; target = current; }
            }

            Vector2 radius = new(MathF.Sqrt(best));
            foreach (int j in s.Grid.Query(origin - radius, origin + radius))
            {
                if (s.Team[j] == team || s.Hp[j] <= 0) continue;
                float d2 = Vector2.DistanceSquared(origin, s.Pos[j]);
                if (d2 > best || (d2 == best && target >= 0 && j >= target)) continue;
                target = j;
                best = d2;
            }

            if (target >= 0 && s.Cover != null && float.IsFinite(s.Cover.Trace(origin,s.Pos[target],0)))
            {
                // Do not fire at a wall. Route towards a corner to regain sight.
                s.Target[i] = -1;
                s.Aim[i] = Unit(s.Pos[target] - origin);
                s.Move[i] = s.Cover.Steer(origin,s.Pos[target],s.Radius[i]);
                s.Fire[i] = s.Boost[i] = false;
                continue;
            }
            s.Target[i] = target;
            bool canBoost = s.Fuel[i] > gun.FuelMax * 0.23f && gun.Speed > gun.Walk;
            if (target < 0)
            {
                int anchor = _anchorA >= 0 && s.Team[_anchorA] != team ? _anchorA : _anchorB;
                Vector2 pursuit = anchor >= 0 ? s.Pos[anchor] - origin : default;
                s.Move[i] = Unit(pursuit);
                if (s.Move[i] != Vector2.Zero) s.Aim[i] = s.Move[i];
                s.Fire[i] = false;
                s.Boost[i] = canBoost && s.Move[i] != Vector2.Zero;
                continue;
            }

            Vector2 delta = s.Pos[target] - origin;
            float distance = delta.Length();
            float lead = MathF.Max(0, distance - gun.Muzzle) / MathF.Max(1, gun.BulletSpeed);
            Vector2 predicted = delta + s.Vel[target] * lead;
            Vector2 aim = Unit(predicted);
            // Counter the actual lateral offset of the baked firing socket,
            // without snapping the torso through targets at close range.
            float lateral = Math.Clamp(gun.MuzzleSide / MathF.Max(1,predicted.Length()),-.173648f,.173648f);
            s.Aim[i] = aim * MathF.Sqrt(1-lateral*lateral) + new Vector2(aim.Y,-aim.X) * lateral;
            s.Fire[i] = s.Ammo[i] > 0 || s.Reserve[i] > 0;

            float standoff = reach * (0.39f + (i % 7) * 0.024f);
            bool exposed = s.Reload[i] > 0 || s.Dp[i] > 750 || !s.Fire[i];
            float forward = exposed || distance < standoff * 0.55f ? -1f : distance > standoff ? 1f : 0f;
            float flank = ((i / 2 + s.Tick / 96) & 1) == 0 ? 1f : -1f;
            s.Move[i] = Unit(delta * forward + new Vector2(-delta.Y, delta.X) * (flank * 0.45f));
            s.Boost[i] = canBoost && (distance > reach * 0.73f || (forward < 0 && distance < standoff));
        }
        if (decisions > 0) Interlocked.Add(ref Decisions, decisions);
    }

    private static Vector2 Unit(Vector2 v)
    {
        float n = v.LengthSquared();
        return n > 1e-8f ? v / MathF.Sqrt(n) : Vector2.Zero;
    }

    internal void Trigger() => _s.For(_s.Count, _trigger);

    private bool InArc(int i, float range)
    {
        var s = _s;
        int j = s.Target[i];
        if ((uint)j >= (uint)s.Count || s.Hp[j] <= 0 || s.Team[j] == s.Team[i] ||
            Vector2.DistanceSquared(s.Pos[i], s.Pos[j]) > range * range) return false;
        var (sin, cos) = MathF.SinCos(s.Facing[i]);
        return Vector2.Dot(new Vector2(cos, sin), s.Aim[i]) >= AimDot;
    }

    private void TriggerRows(int start, int end)
    {
        var s = _s;
        int requests = 0, reloads = 0;
        for (int i = start; i < end; ++i)
        {
            s.Shot[i] = false;
            if (i == s.External) continue;
            if (s.Hp[i] <= 0) { _burst[i] = 0; continue; }
            ref readonly var gun = ref s.Specs[i];
            float previous = s.Cooldown[i];
            float time = previous - Sim.Dt;
            s.Cooldown[i] = time > Epsilon ? time : 0;
            float carry = previous > 0 && time < 0 ? -time : 0;
            if (s.Reload[i] > 0 || s.Ammo[i] <= 0)
            {
                _burst[i] = 0;
                if (s.Reload[i] <= 0)
                {
                    if (s.Reserve[i] <= 0) continue;
                    s.Reload[i] = gun.ReloadTime;
                    if (s.Reload[i] > 0) continue;
                }
                s.Reload[i] = MathF.Max(0, s.Reload[i] - Sim.Dt);
                if (s.Reload[i] > Epsilon) continue;
                s.Reload[i] = 0;
                int load = Math.Clamp(gun.Magazine - s.Ammo[i], 0, s.Reserve[i]);
                s.Ammo[i] += load;
                s.Reserve[i] -= load;
                if (load > 0) ++reloads;
                if (s.Ammo[i] <= 0) continue;
                carry = 0;
            }
            if (s.Stun[i] > 0) { _burst[i] = 0; continue; }

            if (_burst[i] > 0)
            {
                // A committed salvo follows the barrel even after button-up.
                _spacing[i] -= Sim.Dt;
                if (_spacing[i] > Epsilon) continue;
                --_burst[i];
                _spacing[i] += MathF.Max(Sim.Dt, gun.Spacing);
            }
            else
            {
                if (s.Cooldown[i] > 0 || !s.Fire[i] || (!s.Manual[i] && !InArc(i, gun.Range))) continue;
                _burst[i] = Math.Min(s.Ammo[i], Math.Max(1, gun.Burst)) - 1;
                _spacing[i] = MathF.Max(Sim.Dt, gun.Spacing);
                s.Cooldown[i] = MathF.Max(Sim.Dt, gun.Rate) - carry;
            }

            s.Shot[i] = true;
            ++requests;
            if (--s.Ammo[i] == 0 && s.Reserve[i] > 0) s.Reload[i] = gun.ReloadTime;
        }
        if (requests > 0) Interlocked.Add(ref Requests, requests);
        if (reloads > 0) Interlocked.Add(ref Reloads, reloads);
    }
}
