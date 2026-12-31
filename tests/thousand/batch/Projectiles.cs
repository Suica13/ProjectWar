using System;
using System.Numerics;

namespace Thousand;

// Arena-only flat, single-hit guns. Workers read the post-movement snapshot;
// damage, kills and the compacted shot/event order have one serial writer.
internal sealed class Projectiles
{
    internal int Capacity => rounds.Length;
    internal readonly float[] Shield, Armor, ArmorFlat, DpArmor, DpFlat, ShieldArmor, ShieldFlat;
    private readonly Guard[] guards;
    // RGM-79 neutral pose: root (11.55,-10) + layer (-5.55,-7),
    // 2.6 world units per source pixel. The shield is on the left arm,
    // not a frontal damage cone. No animated bones in this flat arena.
    private readonly struct Guard
    {
        private readonly Vector2 center, axis;
        internal Guard(Vector2 pos, float facing)
        {
            var (y, x) = MathF.SinCos(facing);
            center = pos + new Vector2(15.6f * x + 44.2f * y, 15.6f * y - 44.2f * x);
            const float cos10 = 0.98480775f, sin10 = 0.17364818f;
            axis = new Vector2(x * cos10 - y * sin10, x * sin10 + y * cos10);
        }

        private static bool Clip(float start, float delta, float extent, ref float lo, ref float hi)
        {
            if (MathF.Abs(delta) < .00001f) return MathF.Abs(start) <= extent;
            float a = (-extent - start) / delta, b = (extent - start) / delta;
            lo = MathF.Max(lo, MathF.Min(a, b));
            hi = MathF.Min(hi, MathF.Max(a, b));
            return lo <= hi;
        }

        internal float Intersect(Vector2 from, Vector2 delta)
        {
            Vector2 p = from - center;
            Vector2 normal = new(-axis.Y, axis.X);
            float lo = 0, hi = 1;
            return Clip(Vector2.Dot(p, axis), Vector2.Dot(delta, axis), 31, ref lo, ref hi) &&
                   Clip(Vector2.Dot(p, normal), Vector2.Dot(delta, normal), 7, ref lo, ref hi)
                ? lo : float.PositiveInfinity;
        }
    }
    private const float Daze = 750f, Stagger = 1000f, Recovery = 500f;
    private const int RecoveryDelay = 180, Protection = 180; // 60 Hz
    private struct Round
    {
        internal Vector2 P, V;
        internal float Remaining, Step, Damage, Dp;
        internal int Source, Team;
    }

    private readonly record struct Contact(int Target, Vector2 Point, bool Blocked);
    private readonly record struct Impact(int Source, int Target, Vector2 Point, bool Blocked, bool Broke);

    private readonly Sim s;
    private Round[] rounds;
    private Contact[] contacts;
    private Impact[] events;
    private readonly int[] delay, grace;
    private readonly bool[] stunned, down;
    private readonly Action<int,int> trace;
    private Vector2 padding;
    private uint spreadSeed = 0x99351177u;

    internal int Count, ImpactCount;
    internal long Hits, Fired, Dropped;
    internal Vector2 Position(int i) => rounds[i].P;
    internal Vector2 Velocity(int i) => rounds[i].V;
    internal Vector2 ImpactPosition(int i) => events[i].Point;
    internal int Victim(int i) => events[i].Target;
    internal int Attacker(int i) => events[i].Source;
    internal bool ShieldHit(int i) => events[i].Blocked;
    internal bool ShieldBreak(int i) => events[i].Broke;

    internal void EquipInfantry(int i, bool gm)
    {
        Armor[i] = .15f;
        ArmorFlat[i] = gm ? 37.5f : 17.5f;
        DpArmor[i] = gm ? .15f : .125f;
        DpFlat[i] = gm ? 7.5f : 0;
        Shield[i] = gm ? 8000 : 0;
        ShieldArmor[i] = gm ? .05f : 0;
        ShieldFlat[i] = gm ? 12.5f : 0;
    }

    internal Projectiles(Sim sim)
    {
        s = sim;
        int capacity = Math.Max(2400, s.Count * 16);
        rounds = new Round[capacity];
        contacts = new Contact[capacity];
        events = new Impact[capacity];
        guards = new Guard[s.Count];
        Shield = new float[s.Count];
        Armor = new float[s.Count];
        ArmorFlat = new float[s.Count];
        DpArmor = new float[s.Count];
        DpFlat = new float[s.Count];
        ShieldArmor = new float[s.Count];
        ShieldFlat = new float[s.Count];
        delay = new int[s.Count];
        grace = new int[s.Count];
        stunned = new bool[s.Count];
        down = new bool[s.Count];
        trace = Trace;
    }

    internal void Step()
    {
        ImpactCount = 0;
        float radius = 0;
        for (int i = 0; i < s.Count; ++i)
        {
            if (s.Hp[i] <= 0) continue;
            radius = MathF.Max(radius, s.Radius[i]);
            if (Shield[i] > 0)
            {
                guards[i] = new Guard(s.Pos[i], s.Facing[i]);
                radius = MathF.Max(radius, 80);
            }
            Recover(i);
            if (s.Shot[i]) Launch(i);
        }
        if (Count == 0) return;
        padding = new Vector2(radius);
        if (Count < 256) Trace(0, Count);
        else s.For(Count, trace);

        // The game visits shots newest first. A kill invalidates only later
        // queries which chose this victim, not every path in the volley.
        int packed = Count;
        for (int i = Count - 1; i >= 0; --i)
        {
            ref Round r = ref rounds[i];
            Contact hit = contacts[i];
            if (hit.Target >= 0 && (s.Hp[hit.Target] <= 0 || (hit.Blocked && Shield[hit.Target] <= 0)))
                hit = Sweep(in r);
            if (hit.Target >= 0)
            {
                Apply(hit.Target, in r, hit.Blocked);
                events[ImpactCount++] = new Impact(r.Source, hit.Target, hit.Point, hit.Blocked,
                    hit.Blocked && Shield[hit.Target] <= 0);
                ++Hits;
                continue;
            }
            if (hit.Target == -2) continue;
            r.Remaining -= r.Step;
            if (r.Remaining <= 0) continue;
            r.P = hit.Point;
            if (--packed != i) rounds[packed] = r;
        }
        // Compact once, keeping chronological order. Never swap-remove:
        // that would change next tick's simultaneous hit resolution.
        if (packed == 0) return;
        Count -= packed;
        if (Count > 0) Array.Copy(rounds, packed, rounds, 0, Count);
    }

    private void Launch(int i)
    {
        var spec = s.Specs[i];
        if (Count >= Capacity)
        {
            // A rare oversized volley grows only on the serial launch side.
            // Old contacts and events are scratch; preserve live rounds only.
            int size = checked(Capacity * 2);
            Array.Resize(ref rounds, size);
            contacts = new Contact[size];
            events = new Impact[size];
        }
        if (spec.Range <= 0 || spec.BulletSpeed <= 0)
        {
            ++Dropped;
            return;
        }
        // Consume spread in stable shooter order, outside the worker pool.
        uint x = spreadSeed;
        x ^= x << 13;
        x ^= x >> 17;
        spreadSeed = x ^ (x << 5);
        float jitter = ((spreadSeed >> 8) * (2f / 16777216f) - 1f) * spec.Spread;
        var (sin, cos) = MathF.SinCos(s.Facing[i]);
        var (dy, dx) = MathF.SinCos((s.External == i ? MathF.Atan2(s.ExternalDirection.Y, s.ExternalDirection.X) : s.Facing[i]) + jitter);
        rounds[Count++] = new Round
        {
            P = s.External == i ? s.ExternalMuzzle : s.Pos[i] + new Vector2(cos, sin) * spec.Muzzle + new Vector2(-sin,cos) * spec.MuzzleSide,
            V = new Vector2(dx, dy) * spec.BulletSpeed,
            Remaining = spec.Range,
            Step = spec.BulletSpeed * Sim.Dt,
            Damage = spec.Damage, Dp = spec.Impact,
            Source = i, Team = s.Team[i]
        };
        ++Fired;
    }

    private void Trace(int start, int end)
    {
        for (int i = start; i < end; ++i)
            contacts[i] = Sweep(in rounds[i]);
    }

    private Contact Sweep(in Round r)
    {
        Vector2 a = r.P;
        Vector2 v = r.V * (r.Remaining < r.Step ? Sim.Dt * (r.Remaining / r.Step) : Sim.Dt);
        Vector2 b = a + v;
        Vector2 min = Vector2.Min(a, b) - padding;
        Vector2 max = Vector2.Max(a, b) + padding;
        double dx = v.X, dy = v.Y;
        double len2 = dx * dx + dy * dy, best = 1d;
        int victim = -1;
        bool blocked = false;
        foreach (int j in s.Grid.Query(min, max))
        {
            if (s.Team[j] == r.Team || j == r.Source || s.Hp[j] <= 0) continue;
            Vector2 p = s.Pos[j];
            if (p.X < min.X || p.X > max.X || p.Y < min.Y || p.Y > max.Y) continue;
            if (Shield[j] > 0)
            {
                double contact = guards[j].Intersect(a, v);
                if (contact < best || (contact == best && (victim < 0 || j < victim)))
                {
                    victim = j;
                    best = contact;
                    blocked = true;
                }
            }
            // Solve in segment fractions, including starts inside, tangencies
            // and the endpoint. Use the conjugate root near t=0.
            double x = (double)p.X - a.X, y = (double)p.Y - a.Y;
            double radius = s.Radius[j];
            double c = x * x + y * y - radius * radius;
            double t = 0;
            if (c > 0)
            {
                double dot = dx * x + dy * y;
                if (dot <= 0) continue;
                double disc = dot * dot - len2 * c;
                if (disc < 0) continue;
                t = c / (dot + Math.Sqrt(disc));
            }
            if (t > best || (t == best && victim >= 0 && j >= victim)) continue;
            victim = j;
            blocked = false;
            best = t;
        }
        if (s.Cover != null)
        {
            float wall = s.Cover.Trace(a,b,0);
            if (wall <= (float)best) return new Contact(-2,a + v * wall,false);
        }
        return new Contact(victim, victim < 0 ? b : a + v * (float)best, blocked);
    }

    private static float Damage(float damage, float armor, float flat, float critical)
    {
        float adjusted = damage * (1f - Math.Clamp(armor, 0f, 1f)) - flat;
        return MathF.Round(MathF.Max(0, adjusted) * critical, MidpointRounding.AwayFromZero);
    }

    private void Apply(int i, in Round r, bool blocked)
    {
        if (blocked)
        {
            // Match unit_health: overflow is already mitigated; no second
            // reduction, rear multiplier, DP or stagger on a shield contact.
            float damage = Damage(r.Damage, ShieldArmor[i], ShieldFlat[i], 1);
            float spill = MathF.Max(0, damage - Shield[i]);
            Shield[i] = MathF.Max(0, Shield[i] - damage);
            s.Hp[i] = MathF.Max(0f, s.Hp[i] - spill);
            return;
        }
        var (y, x) = MathF.SinCos(s.Facing[i]);
        float critical = Vector2.Dot(new Vector2(x, y), r.P - s.Pos[i]) < 0 ? 1.25f : 1f;
        s.Hp[i] = MathF.Max(0f, s.Hp[i] - Damage(r.Damage, Armor[i], ArmorFlat[i], critical));
        delay[i] = RecoveryDelay;
        if (down[i] || grace[i] > 0 || s.Hp[i] <= 0) return;
        float dp = MathF.Max(0, r.Dp * critical * (1f - Math.Clamp(DpArmor[i], 0f, 1f)) - DpFlat[i]);
        s.Dp[i] = MathF.Min(Stagger, s.Dp[i] + dp);
        if (s.Dp[i] >= Stagger)
        {
            stunned[i] = down[i] = true;
            s.Stun[i] = 2f;
        }
        else if (s.Dp[i] >= Daze && s.Stun[i] <= 0)
        {
            stunned[i] = true;
            s.Stun[i] = 1f;
        }
    }

    private void Recover(int i)
    {
        // Sim owns the stun countdown. Only a completed knockdown grants
        // protection; a daze can be upgraded by subsequent hits.
        if (grace[i] > 0) --grace[i];
        if (delay[i] > 0) --delay[i];
        if (s.Stun[i] > 0) return;
        if (stunned[i])
        {
            if (down[i]) grace[i] = Protection;
            stunned[i] = down[i] = false;
            delay[i] = 0;
            s.Dp[i] = 0f;
        }
        else if (delay[i] == 0 && s.Dp[i] > 0)
            s.Dp[i] = MathF.Max(0f, s.Dp[i] - Recovery * Sim.Dt);
    }
}
