using System;
using System.Numerics;

namespace ProjectWar.Fleet;

public sealed partial class FleetBattle
{
    // One cell exceeds maximum hull extent plus distance travelled in a step.
    private const int Cell = 360, Width = 26, Height = 22;
    private readonly int[] _heads = new int[Width * Height], _next;
    private static int X(float x) => Math.Clamp((int)((x + Bounds.X) / Cell), 0, Width-1);
    private static int Y(float y) => Math.Clamp((int)((y + Bounds.Y) / Cell), 0, Height-1);

    private void IndexUnits()
    {
        Array.Fill(_heads, -1);
        Array.Clear(_center);
        Array.Clear(_alive);
        for (int i = Units.Length - 1; i >= 0; i--)
        {
            ref readonly var u = ref Units[i];
            if (u.Hp <= 0) continue;
            _center[u.Fleet] += u.Position;
            _alive[u.Fleet]++;
            int node = Y(u.Position.Y)*Width + X(u.Position.X);
            _next[i] = _heads[node];
            _heads[node] = i;
        }
        for (int i = 0; i < WingCount; i++) if (_alive[i] > 0) _center[i] /= _alive[i];
    }

    private int Acquire(int i)
    {
        ref readonly var u = ref Units[i];
        int cx = X(u.Position.X), cy = Y(u.Position.Y), target = -1;
        float best = float.MaxValue;
        for (int ring = 0; ring < Width && best > (ring - 1) * (ring - 1) * Cell * Cell; ring++)
        {
            for (int y = Math.Max(cy-ring,0); y <= Math.Min(cy+ring,Height-1); y++)
            for (int x = Math.Max(cx-ring,0); x <= Math.Min(cx+ring,Width-1); x++)
            {
                if (Math.Abs(y-cy) != ring && Math.Abs(x-cx) != ring) continue;
                for (int j = _heads[y*Width+x]; j >= 0; j = _next[j])
                {
                    ref readonly var other = ref Units[j];
                    if (other.Fleet/4 == u.Fleet/4 || other.Hp <= 0) continue;
                    float d = Vector2.DistanceSquared(other.Position, u.Position);
                    if (d >= best) continue;
                    best = d;
                    target = j;
                }
            }
        }
        return target;
    }

    private Vector2 Separation(int index)
    {
        ref readonly var u = ref Units[index];
        Vector2 p = u.Position, correction = default;
        int cx = X(p.X), cy = Y(p.Y);
        float radius = u.Design < 2 ? 162 : Designs[u.Design].Radius + 13;
        for (int y = Math.Max(0,cy-1); y <= Math.Min(cy+1,Height-1); y++)
        for (int x = Math.Max(0,cx-1); x <= Math.Min(cx+1,Width-1); x++)
        for (int j = _heads[y*Width+x]; j >= 0; j = _next[j])
        {
            if (j == index) continue;
            ref readonly var v = ref Units[j];
            float limit = radius + (v.Design < 2 ? 162 : Designs[v.Design].Radius + 13);
            var away = p - v.Position;
            float sq = away.LengthSquared();
            if (sq >= limit*limit) continue;
            if (sq < .001f) { correction.X += index < j ? 1 : -1; continue; }
            correction += away * (2.5f / MathF.Sqrt(sq) - 2.5f / limit);
        }
        return correction;
    }

    internal struct Projectile
    {
        public Vector2 Position, Ray;
        public RoundKind Kind;
        public float Speed, Left, Damage;
        public int Team;
    }
    internal struct Flash { public Vector2 Position; public int Tick; public bool Kill; }
    internal Projectile[] _rounds;
    internal readonly Flash[] Flashes = new Flash[1024];
    private int _count, _flashes;

    private void Launch(Vector2 p, Vector2 dir, Mount weapon, int side)
    {
        if (_count == _rounds.Length) Array.Resize(ref _rounds, _count * 2);
        _rounds[_count++] = new Projectile { Position=p, Ray=dir, Left=weapon.Range, Speed=weapon.Speed,
            Damage=weapon.Damage, Team=side, Kind=weapon.Kind };
        Fired++;
        Peak = Math.Max(Peak,_count);
    }

    // Entry distance on a normalized ray. A ship is a rotated capsule, with
    // parallel sides and two circular ends. Starting inside counts at distance 0.
    internal static float Entry(Vector2 from, Vector2 dir, float radius, float half, float angle)
    {
        static float Circle(Vector2 p, Vector2 d, float r)
        {
            float c = p.LengthSquared() - r*r;
            if (c <= 0) return 0;
            float b = Vector2.Dot(p,d);
            float det = b*b - c;
            return b < 0 && det >= 0 ? -b - MathF.Sqrt(det) : float.PositiveInfinity;
        }
        if (half == 0) return Circle(from,dir,radius);
        var inverse = Direction(-angle);
        var o = Rotate(inverse,from);
        var v = Rotate(inverse,dir);
        if (MathF.Abs(o.X) <= half && MathF.Abs(o.Y) <= radius) return 0;
        var cap = new Vector2(half,0);
        float near = MathF.Min(Circle(o-cap,v,radius), Circle(o+cap,v,radius));
        if (MathF.Abs(v.Y) > .00001f)
        {
            float t = (MathF.CopySign(radius,o.Y)-o.Y)/v.Y;
            if (t >= 0 && MathF.Abs(o.X+t*v.X) <= half) near = MathF.Min(near,t);
        }
        return near;
    }

    private void Fly()
    {
        int keep = 0;
        for (int i = 0; i < _count; i++)
        {
            var r = _rounds[i];
            float length = MathF.Min(r.Left, r.Speed*Dt);
            int cx = X(r.Position.X), cy = Y(r.Position.Y), hit = -1;
            float nearest = length;
            for (int y = Math.Max(0,cy-1); y <= Math.Min(cy+1,Height-1); y++)
            for (int x = Math.Max(0,cx-1); x <= Math.Min(cx+1,Width-1); x++)
            for (int j = _heads[y*Width+x]; j >= 0; j = _next[j])
            {
                ref readonly var u = ref Units[j];
                if (u.Fleet/4 == r.Team || u.Hp <= 0) continue;
                var shape = Designs[u.Design];
                var rel = r.Position - u.Position;
                float bound = shape.Radius + shape.HalfHull + nearest;
                if (rel.LengthSquared() > bound*bound) continue;
                float t = Entry(rel,r.Ray,shape.Radius,shape.HalfHull,u.Angle);
                if (t < nearest || (t == nearest && (hit < 0 || j < hit))) { hit = j; nearest = t; }
            }
            if (hit >= 0)
            {
                Hits++;
                ref Unit victim = ref Units[hit];
                victim.Hp -= r.Damage;
                bool killed = victim.Hp <= 0;
                if (killed)
                {
                    Lost++;
                    if (Endurance) victim.Hp = Designs[victim.Design].Health;
                    else
                    {
                        victim.Hp = 0;
                        _center[victim.Fleet] = --_alive[victim.Fleet] == 0 ? default :
                            (_center[victim.Fleet] * (_alive[victim.Fleet]+1) - victim.Position)/_alive[victim.Fleet];
                    }
                }
                Flashes[_flashes++ % Flashes.Length] = new Flash {
                    Tick = Tick+1, Position = r.Position + nearest*r.Ray, Kill = killed
                };
                continue;
            }
            r.Position += length * r.Ray;
            r.Left -= length;
            if (r.Left > 0) _rounds[keep++] = r;
        }
        _count = keep;
    }
}
