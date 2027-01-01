using System;
using System.Numerics;

namespace ProjectWar.Fleet;

public sealed partial class FleetBattle
{
    public int ShieldBlocks { get; private set; }
    public int SplashHits { get; private set; }

    internal static float BlastScale(in Projectile shot, float distance)
    {
        if (distance > shot.Blast) return 0;
        if (distance <= shot.Inner) return 1;
        if (!shot.SmoothEdge) return shot.Edge;
        return 1 + (shot.Edge-1) * (distance-shot.Inner) / (shot.Blast-shot.Inner);
    }

    internal void ResolveHit(in Projectile shot, int direct, Vector2 point)
    {
        if (direct == Pilot)
        {
            // Resolve the player's real shield pose, resistances and stagger once in the actor.
            Incoming.Add(new IncomingRound(shot.Owner,point,shot.Ray));
            return;
        }
        if (_ground != null)
        {
            GroundHit(direct,point,shot.Ray,shot.Damage,shot.Dp,shot.Stress);
            return;
        }
        ApplyDamage(direct,point,-shot.Ray,shot.Damage,shot.Blast);
        if (shot.Blast<=0) return;

        // Measure from the closest point on the hull, not the ship centre.
        // Direct damage already includes the warhead, so never apply it twice.
        float reach = shot.Blast + _maxExtent;
        int x0=X(point.X-reach), x1=X(point.X+reach), y1=Y(point.Y+reach);
        for (int y=Y(point.Y-reach); y<=y1; y++)
        for (int x=x0; x<=x1; x++)
        for (int j=_heads[y*Width+x]; j>=0; j=_next[j])
        {
            ref readonly var u = ref Units[j];
            if (j==direct || u.Hp<=0 || u.Fleet/FriendlyWings==shot.Team) continue;
            var shape = Designs[u.Design];
            Vector2 offset = point-u.Position;
            if (offset.LengthSquared()>reach*reach) continue;
            var center = u.Position;
            if (shape.HalfHull>0)
            {
                Vector2 axis = Direction(u.Angle);
                center += axis*Math.Clamp(Vector2.Dot(offset,axis),-shape.HalfHull,shape.HalfHull);
            }
            Vector2 delta = point-center;
            float length = delta.Length();
            float factor = BlastScale(in shot,Math.Max(0,length-shape.Radius));
            if (factor<=0) continue;
            Vector2 incoming = length>.001f ? delta/length : -shot.Ray;
            ApplyDamage(j,center+incoming*Math.Min(length,shape.Radius),incoming,shot.Damage*factor,0);
            SplashHits++;
        }
    }

    private void ApplyDamage(int index, Vector2 contact, Vector2 incoming, float amount, float blast)
    {
        if (_ground != null && (_ground[index].Grace > Tick || _ground[index].EvadeUntil > Tick)) return;
        ref Unit victim = ref Units[index];
        var spec = Designs[victim.Design];
        bool block = false, broken = false;
        // Shield is carried to port. Approximate its coverage by a forward-port sector.
        if (victim.Shield>0 && Vector2.Dot(incoming,Direction(victim.Angle-MathF.PI*.25f))>=.5f)
        {
            float absorbed = Math.Min(victim.Shield,amount);
            victim.Shield -= absorbed;
            amount -= absorbed;
            block = true;
            ShieldBlocks++;
        }
        if (victim.Design<2)
        {
            // Test only the struck ship's hardpoints. Transfer damage once to the hull.
            var local = Rotate(Direction(-victim.Angle),contact-victim.Position);
            int station = -1;
            float best = spec.Radius*spec.Radius;
            for (int j=0;j<spec.Guns.Length;j++)
            {
                float d = Vector2.DistanceSquared(local,spec.Guns[j].Pivot);
                if (d<best) { station=j; best=d; }
            }
            if (station>=0)
            {
                ref var gun = ref Guns[victim.FirstGun+station];
                var weapon = spec.Guns[station];
                if (gun.Damage<1 && weapon.Durability>0)
                {
                    gun.Damage = Math.Min(1,gun.Damage + amount/weapon.Durability);
                    amount *= weapon.Transfer;
                    if (gun.Damage>=1)
                    {
                        gun.Target = -1;
                        LostGuns++;
                        broken = true;
                    }
                }
            }
        }
        victim.Hp = Math.Max(0,victim.Hp-amount);
        bool killed = victim.Hp<=0;
        if (killed)
        {
            Lost++;
            if (_ground != null) LoseGroundSeat(index);
            if (Endurance)
            {
                victim.Hp = spec.Health;
                victim.Shield = spec.Shield;
                for (int j=0;j<spec.Guns.Length;j++) Guns[victim.FirstGun+j].Damage=0;
            }
            else
            {
                int f = victim.Fleet;
                _center[f] = --_alive[f]==0 ? default : (_center[f]*(_alive[f]+1)-victim.Position)/_alive[f];
            }
        }
        Flashes[_flashes++ % Flashes.Length] = new Flash {
            Tick=Tick+1, Position=contact, Kill=killed, Block=block, Broken=broken, Radius=blast
        };
    }
}
