using System;
using System.Numerics;

namespace ProjectWar.Fleet;

public sealed partial class FleetBattle
{
    internal readonly record struct Slash(int Start,int End,int Chain,int Duration,int Limit,
        float Reach,float Damage,float DP,float Stress,float Travel,int MoveStart,int MoveEnd,float Angle,float Lunge);

    internal void BeginSlash(int id,int stage,in Slash slash,bool powered)
    {
        ref var seat=ref _ground![id];
        seat.Stage=stage+1;
        seat.StageStart=Tick;
        seat.StageHitA=seat.StageHitB=-1;
        seat.StageHits=seat.Grace=0;
        seat.SwingUntil=Tick+slash.Duration;
        seat.NoFireUntil=seat.CommandUntil=Tick;
        seat.Primary.Burst=seat.Secondary.Burst=0;
        seat.Lunge=powered;
    }

    internal void SlashMotion(int id,in Slash slash)
    {
        ref var seat=ref _ground![id];
        int age=Tick-seat.StageStart;
        seat.CommandUntil=Tick+1;
        seat.Command=default;
        if (age<slash.MoveStart || age>=slash.MoveEnd) return;
        float speed=slash.Travel/((slash.MoveEnd-slash.MoveStart)*Dt);
        if (seat.Lunge) speed*=slash.Lunge;
        seat.Command=Direction(Units[id].Angle+slash.Angle)*speed*seat.Walk;
    }

    // All active hit frames share this stage's contact set. Only a transition
    // to the next authored strike clears it. Both AF loadouts have two targets.
    internal int Sweep(int id,in Slash slash)
    {
        ref var seat=ref _ground![id];
        if (seat.StageHits>=slash.Limit) return 0;
        ref readonly var u=ref Units[id];
        Vector2 p=u.Position,axis=Direction(u.Angle);
        float r=slash.Reach;
        int x0=X(p.X-r),x1=X(p.X+r),y0=Y(p.Y-r),y1=Y(p.Y+r);
        int hits=0;
        for (int y=y0;y<=y1;y++)
        for (int x=x0;x<=x1;x++)
        for (int victim=_heads[y*Width+x];victim>=0;victim=_next[victim])
        {
            ref readonly var v=ref Units[victim];
            if (v.Hp<=0 || v.Fleet/FriendlyWings==u.Fleet/FriendlyWings ||
                victim==seat.StageHitA || victim==seat.StageHitB || _ground[victim].EvadeUntil>Tick) continue;
            Vector2 delta=v.Position-p;
            if (delta.LengthSquared()>r*r || Vector2.Dot(delta,axis)<.15643447f*delta.Length()) continue;
            if (seat.StageHits==0) seat.StageHitA=victim;
            else seat.StageHitB=victim;
            if (victim==Pilot)
                Incoming.Add(new IncomingRound(id,v.Position-axis*34,axis,seat.Stage-1));
            else GroundHit(victim,v.Position-axis*34,axis,slash.Damage*seat.Attack,slash.DP,slash.Stress);
            hits++;
            if (++seat.StageHits>=slash.Limit) return hits;
        }
        return hits;
    }
}
