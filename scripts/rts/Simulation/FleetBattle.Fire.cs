using System;
using System.Numerics;

namespace ProjectWar.Fleet;

public sealed partial class FleetBattle
{
    // Relative traverse is measured from the authored rest angle, not world zero.
    internal struct Battery
    {
        public int Target, Burst, Ammo, Barrel, ShotTick;
        public float Ready, Traverse, LockSince, Damage;
        public Vector2 LastPort;
    }
    public int GuidedShots { get; private set; }
    public int Turns { get; private set; }
    public int LostGuns { get; private set; }

    private static float Wrap(float a)
    {
        if (a > MathF.PI) a -= MathF.Tau;
        if (a < -MathF.PI) a += MathF.Tau;
        return a;
    }

    internal static float Traverse(float from, float to, float limit)
    {
        // A constrained mount must take the long way round the stern stop.
        float d = limit >= MathF.PI ? Wrap(to-from) : Math.Clamp(to,-limit,limit)-from;
        float next = from + Math.Clamp(d,-MathF.PI*Dt,MathF.PI*Dt);
        return limit >= MathF.PI ? Wrap(next) : Math.Clamp(next,-limit,limit);
    }

    private static Vector2 Aim(Vector2 delta, Vector2 velocity, float speed)
    {
        // Positive intercept root, written to avoid subtracting two similar values.
        float d = delta.LengthSquared(), b = Vector2.Dot(delta,velocity);
        float det = b*b + d*(speed*speed - velocity.LengthSquared());
        if (det <= 0) return delta;
        float divisor = MathF.Sqrt(det)-b;
        return divisor > .01f ? delta + velocity * (d/divisor) : delta;
    }

    private bool InArc(int target, Mount m, Vector2 pivot, Vector2 home, float cosArc)
    {
        if (target < 0 || Units[target].Hp<=0) return false;
        var d = Units[target].Position-pivot;
        float distance = d.LengthSquared();
        if (distance > m.Range*m.Range || distance < .01f) return false;
        return m.Arc >= MathF.PI || Vector2.Dot(d,home) >= MathF.Sqrt(distance)*cosArc;
    }

    private int SelectTarget(ref Unit u, ref Battery gun, Mount m, Vector2 pivot, int nearest, int slot)
    {
        int focus = Focus[u.Fleet];
        int current = gun.Target;
        var home = Direction(u.Angle+m.Rest);
        float cosArc = MathF.Cos(m.Arc);
        if (InArc(focus,m,pivot,home,cosArc)) return focus;
        if (InArc(current,m,pivot,home,cosArc) && (m.Lock > 0 || gun.Burst>0 || (Tick+slot)%12!=0)) return current;
        if (InArc(nearest,m,pivot,home,cosArc)) return nearest;
        if (InArc(current,m,pivot,home,cosArc)) return current;
        // Only search the sector when the shared target is blocked or not in arc.
        if (Tick>0 && (Tick+slot)%12!=0) return -1;
        float best = m.Range*m.Range;
        int result = -1;
        int x0=X(pivot.X-m.Range), x1=X(pivot.X+m.Range), y1=Y(pivot.Y+m.Range);
        for (int y=Y(pivot.Y-m.Range); y<=y1; y++)
        for (int x=x0; x<=x1; x++)
        for (int i=_heads[y*Width+x]; i>=0; i=_next[i])
        {
            if (Units[i].Fleet/4==u.Fleet/4) continue;
            float dist = Vector2.DistanceSquared(pivot,Units[i].Position);
            if (dist>=best || !InArc(i,m,pivot,home,cosArc)) continue;
            result=i;
            best=dist;
        }
        return result;
    }

    private void Fire(ref Unit u, int nearest)
    {
        var mounts = Designs[u.Design].Guns;
        var facing = Direction(u.Angle);
        float now = Tick * Dt;
        bool ship = u.Design<2;
        for (int j=0;j<mounts.Length;j++)
        {
            int slot = u.FirstGun+j;
            ref Battery gun = ref Guns[slot];
            if (gun.Damage >= 1) continue;
            var m = mounts[j];
            bool ready = now+.00001f >= gun.Ready;
            if (!ready && !ship && m.Lock<=0) continue;
            var pivot = u.Position + Rotate(facing,m.Pivot);
            int target = ship ? SelectTarget(ref u,ref gun,m,pivot,nearest,slot) : nearest;
            if (!ship && Vector2.DistanceSquared(Units[target].Position,pivot)>m.Range*m.Range) target=-1;
            if (target != gun.Target)
            {
                gun.Target = target;
                gun.LockSince = now;
            }
            if (target<0)
            {
                if (ship) gun.Traverse = Traverse(gun.Traverse,0,m.Arc);
                continue;
            }
            var delta = Units[target].Position-pivot;
            if (delta.LengthSquared()<.01f) continue;
            Vector2 lead = m.Tracking>0 ? delta : Aim(delta,Units[target].Velocity,m.Speed);
            Vector2 axis;
            if (ship)
            {
                float desired = Wrap(Wrap(MathF.Atan2(lead.Y,lead.X)-u.Angle)-m.Rest);
                gun.Traverse = Traverse(gun.Traverse,desired,m.Arc);
                if (!ready || MathF.Abs(Wrap(desired-gun.Traverse)) > .038f) continue;
                axis = Direction(u.Angle + m.Rest + gun.Traverse);
            }
            else
            {
                if (!ready) continue;
                axis = Vector2.Normalize(lead);
                if (Vector2.Dot(axis,facing)<.92f) continue;
            }
            if (now-gun.LockSince+.00001f < m.Lock) continue;
            do
            {
                var barrel = m.Barrels[gun.Burst % m.Barrels.Length];
                Vector2 offset = barrel.Local;
                offset.Y += (gun.Barrel++ & 1)*barrel.Alternate;
                Vector2 origin = pivot + Rotate(axis,offset);
                Vector2 ray = Rotate(axis,Direction((Next()-.5f)*m.Spread));
                Launch(origin,ray,m,u.Fleet/4,target);
                gun.ShotTick=Tick+1;
                gun.LastPort=offset;
                bool empty = m.Magazine>0 && --gun.Ammo==0;
                int previous=gun.Burst++;
                if (gun.Burst==m.Times.Length || empty)
                {
                    gun.Burst=0;
                    gun.Ready=now+(empty ? m.Reload : m.Cooldown);
                    if (empty) gun.Ammo=m.Magazine;
                    break;
                }
                gun.Ready=now+m.Times[gun.Burst]-m.Times[previous];
            } while (gun.Ready <= now+.00001f);
        }
    }
}
