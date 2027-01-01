using System;
using System.Numerics;

namespace ProjectWar.Fleet;

public sealed partial class FleetBattle
{
    // Centre grid for neighbours, search and splash. Projectile queries have
    // different locality and use a padded coverage grid below.
    private const int Cell = 360, Width = 26, Height = 22;
    private readonly float _maxExtent;
    private readonly int[] _heads = new int[Width * Height], _next;
    private static int X(float x) => Math.Clamp((int)((x + Bounds.X) / Cell), 0, Width-1);
    private static int Y(float y) => Math.Clamp((int)((y + Bounds.Y) / Cell), 0, Height-1);

    private readonly ImpactIndex _impacts;

    // Insert a hull into all cells that a hostile shot could reach within one
    // step. A shot then reads one list, even at an edge or corner. Entry()
    // remains the sole narrow phase and decides the first contact.
    private sealed class ImpactIndex
    {
        private const int Pitch = 128;
        private static readonly int Columns = (int)(2*Bounds.X/Pitch)+1;
        private static readonly int Rows = (int)(2*Bounds.Y/Pitch)+1;
        private readonly float[] _padding;
        private readonly int[] _first = new int[Columns*Rows*2];
        internal readonly (int Unit, int Next)[] Links;
        private int _count;

        public ImpactIndex(Unit[] units, Design[] designs)
        {
            float travel=0;
            foreach (var design in designs)
                foreach (var m in design.Guns) travel=Math.Max(travel,m.Speed*Dt);
            _padding=new float[designs.Length];
            for (int i=0;i<designs.Length;i++)
                _padding[i] = designs[i].HalfHull+designs[i].Radius+travel+.01f;
            int capacity=0;
            foreach (ref readonly var u in units.AsSpan())
            {
                int span = (int)MathF.Ceiling(2*_padding[u.Design]/Pitch)+1;
                capacity+=span*span;
            }
            Links=new (int,int)[capacity];
        }

        private static int Col(float x) => Math.Clamp((int)((x+Bounds.X)/Pitch),0,Columns-1);
        private static int Row(float y) => Math.Clamp((int)((y+Bounds.Y)/Pitch),0,Rows-1);
        internal void Clear() { Array.Fill(_first,-1); _count=0; }
        internal int First(Vector2 p, int team) => _first[(team*Rows+Row(p.Y))*Columns+Col(p.X)];

        internal void Add(int index, in Unit unit)
        {
            var p=unit.Position;
            float pad=_padding[unit.Design];
            int x0=Col(p.X-pad), x1=Col(p.X+pad), y1=Row(p.Y+pad);
            int side=(1-unit.Fleet/FriendlyWings)*Rows;
            for (int y=Row(p.Y-pad);y<=y1;y++)
            {
                int first=(y+side)*Columns;
                for (int x=x0;x<=x1;x++)
                {
                    Links[_count]=(index,_first[first+x]);
                    _first[first+x]=_count++;
                }
            }
        }
    }

    private void IndexUnits()
    {
        Array.Fill(_heads, -1);
        _impacts.Clear();
        Array.Clear(_center);
        Array.Clear(_alive);
        for (int i = Units.Length - 1; i >= 0; i--)
        {
            ref readonly var u = ref Units[i];
            if (u.Hp <= 0) continue;
            _impacts.Add(i,in u);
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
        public float Speed, Left, Damage, Dp, Stress;
        public int Team, Target, TrackUntil, Owner, CheckAfter;
        public float TurnStep, Blast, Inner, Edge;
        public bool Yellow, SmoothEdge;
    }
    internal struct Flash { public Vector2 Position; public int Tick; public bool Kill, Block, Broken; public float Radius; }
    internal Projectile[] _rounds;
    internal readonly Flash[] Flashes = new Flash[1024];
    private int _count, _flashes;

    private void Launch(Vector2 p, Vector2 dir, Mount weapon, int side, int target)
    {
        if (_count == _rounds.Length) Array.Resize(ref _rounds, _count * 2);
        _rounds[_count++] = new Projectile { Position=p, Ray=dir, Left=weapon.Range, Speed=weapon.Speed,
            Damage=weapon.Damage, Team=side, Kind=weapon.Kind, Yellow=weapon.Yellow,
            Target=target, TrackUntil=Tick+(int)MathF.Round(weapon.Tracking/Dt),
            TurnStep=weapon.TurnRate*Dt, Blast=weapon.Blast, Inner=weapon.Inner, Edge=weapon.Edge, SmoothEdge=weapon.SmoothEdge };
        if (weapon.Tracking>0) GuidedShots++;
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

    internal static bool Guide(ref Projectile r, int tick, Vector2 target, bool alive)
    {
        if (tick>=r.TrackUntil || r.TurnStep<=0) return false;
        if (!alive) { r.TrackUntil=tick; return false; }
        var delta = target - r.Position;
        if (delta.LengthSquared()<.01f) return false;
        float error = MathF.Atan2(r.Ray.X*delta.Y-r.Ray.Y*delta.X,Vector2.Dot(r.Ray,delta));
        r.Ray = Rotate(r.Ray,Direction(Math.Clamp(error,-r.TurnStep,r.TurnStep)));
        return true;
    }

    private void Fly()
    {
        int keep = 0;
        for (int i = 0; i < _count; i++)
        {
            var r = _rounds[i];
            if (Tick < r.TrackUntil && Guide(ref r, Tick, Units[r.Target].Position, Units[r.Target].Hp>0)) Turns++;
            float length = MathF.Min(r.Left, r.Speed*Dt);
            int hit=-1;
            float nearest = length;
            var links=_impacts.Links;
            for (int k=_impacts.First(r.Position,r.Team); k>=0; k=links[k].Next)
            {
                int j=links[k].Unit;
                ref readonly var u=ref Units[j];
                if (u.Hp<=0 || (_ground!=null && _ground[j].EvadeUntil>Tick)) continue;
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
                ResolveHit(in r,hit,r.Position + nearest*r.Ray);
                continue;
            }
            r.Position += length * r.Ray;
            r.Left -= length;
            if (r.Left <= 0) continue;
            // Forecast in this pass, only for surviving shots, at most 10 Hz.
            // The next decision step consumes the nearest warning per seat.
            if (PredictThreats && r.CheckAfter<=Tick)
            {
                r.CheckAfter=Tick+6;
                Forecast(r.Position,r.Ray,r.Speed,r.Left,r.Team);
            }
            _rounds[keep++] = r;
        }
        _count = keep;
    }
}
