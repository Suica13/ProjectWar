using System;
using System.Numerics;
using ProjectWar.Battle;
using Part = ProjectWar.Battle.PartRules.Part;

namespace ProjectWar.Fleet;

public sealed partial class FleetBattle
{
    // Immutable specs are shared by a kit. Every seat owns the two feeds and
    // clocks, including while the other hand is attacking or the pilot is away.
    internal sealed record GroundGun(Mount Mount, int Capacity, int Reserve, bool Direct=false,
        float Heat=0, float Recovery=0, float HotRecovery=0, float Dp=0, float Stress=1);

    internal sealed class GroundKit(Mount mount)
    {
        internal GroundGun Main = new(mount,mount.Magazine,mount.Magazine*5);
        internal GroundGun? Sub;
        internal float Strength=100;
        internal int Parts=63;
        internal float DpMax=1000;
    }

    internal struct GroundWeapon
    {
        internal WeaponFeed Feed;
        internal WeaponTimes Time;
        internal int Burst; // 0 is idle, otherwise one-based index into the authored sequence
        internal float Due;
        internal int Barrel;
        internal GroundWeapon(GroundGun gun)
        {
            Feed=new(gun.Direct ? 0 : gun.Capacity,gun.Reserve,gun.Capacity,gun.Direct);
        }
        internal readonly bool Running => Burst!=0;
        internal readonly bool Usable => !Time.Locked && Time.Reload<=0 && (Feed.Direct ? Feed.Reserve : Feed.Rounds)>0;
        internal void Advance(GroundGun spec)
        {
            if (Time.Running(spec.Heat>0))
            {
                var result=new WeaponWork(Time,Feed,spec.Heat>0,Time.Locked ? spec.HotRecovery : spec.Recovery).Integrate(Dt);
                Time=result.Time;
                Feed=result.Feed;
            }
            if (!Feed.Direct && Feed.Rounds==0 && Feed.Reserve>0 && Time.Reload<=0)
                Time=Time with { Reload=spec.Mount.Reload };
            if (Running) Due-=Dt;
        }
        internal void Spend(GroundGun spec)
        {
            Feed=Feed.Direct ? Feed with { Reserve=Feed.Reserve-1 } : Feed with { Rounds=Feed.Rounds-1 };
            double heat=Math.Min(100,Time.Heat+spec.Heat);
            Time=Time with { Heat=heat, Locked=heat>=100 };
            if (!Feed.Direct && Feed.Rounds==0 && Feed.Reserve>0)
                Time=Time with { Reload=spec.Mount.Reload };
        }
    }

    internal int SubShots, BeamShots, Overheats, Breaks;
    internal void FireGround(int id)
    {
        ref var seat=ref _ground![id];
        ref var u=ref Units[id];
        var kit=Kits[u.Design];
        if (seat.Stun>Tick || seat.NoFireUntil>Tick || seat.Swinging || seat.Target<0)
        {
            seat.Primary.Burst=seat.Secondary.Burst=0;
            return;
        }
        if (seat.ArmDisabled) seat.Primary.Burst=0;
        bool head=kit.Sub!=null && !seat.Missing(Part.Head);
        if (!head) seat.Secondary.Burst=0;
        // The secondary may cycle during a reload, thermal lock, disarm or
        // natural gap in the primary trigger. Never pull both triggers at once.
        if (seat.Primary.Running && seat.Secondary.Running)
        {
            // The player may have pulled both triggers before handing control back.
            ShootGround(id,kit.Main,ref seat.Primary,false);
            ShootGround(id,kit.Sub!,ref seat.Secondary,true);
            return;
        }
        bool main=seat.Primary.Running || (!seat.Secondary.Running && !seat.ArmDisabled &&
            seat.Primary.Usable && ((Tick+id*71)%168<36 || kit.Main.Direct));
        if (main) ShootGround(id,kit.Main,ref seat.Primary,false);
        else if (head) ShootGround(id,kit.Sub!,ref seat.Secondary,true);
    }

    private void ShootGround(int id,GroundGun spec,ref GroundWeapon gun,bool sub)
    {
        ref var seat=ref _ground![id];
        ref var u=ref Units[id];
        int victim=seat.Target;
        ref readonly var target=ref Units[victim];
        var m=spec.Mount;
        Vector2 offset=target.Position-u.Position;
        float distance=offset.LengthSquared();
        if (!gun.Usable || target.Hp<=0 || distance>m.Range*m.Range || distance<.01f)
        {
            gun.Burst=0;
            return;
        }
        if (gun.Running ? gun.Due>.00001f : gun.Time.Ready>0) return;
        var axis=Vector2.Normalize(Aim(offset,target.Velocity,m.Speed));
        if (Vector2.Dot(axis,Direction(u.Angle))<.92f) { gun.Burst=0; return; }
        if (!gun.Running)
        {
            gun.Burst=1;
            gun.Time=gun.Time with { Ready=m.Cooldown };
            gun.Due=m.Times[0];
            if (gun.Due>0) return;
        }
        var barrel=m.Barrels[(gun.Burst-1)%m.Barrels.Length];
        Vector2 port=barrel.Local;
        port.Y+=(gun.Barrel++ & 1)*barrel.Alternate;
        Vector2 origin=u.Position+Rotate(axis,port);
        var ray=Rotate(axis,Direction((Next()-.5f)*m.Spread));
        Launch(origin,ray,m,u.Fleet/FriendlyWings,victim);
        ref var round=ref _rounds[_count-1];
        round.Owner=id;
        round.Damage*=seat.Attack;
        round.Dp=spec.Dp;
        round.Stress=spec.Stress;
        gun.Spend(spec);
        if (sub) SubShots++;
        if (spec.Heat>0) BeamShots++;
        if (gun.Time.Locked) Overheats++;
        if (gun.Burst>=m.Times.Length || !gun.Usable) gun.Burst=0;
        else
        {
            gun.Due+=m.Times[gun.Burst]-m.Times[gun.Burst-1];
            gun.Burst++;
        }
        seat.Shots++;
        seat.Grace=0;
        ref var pose=ref Guns[u.FirstGun];
        pose.ShotTick=Tick+1;
        pose.LastPort=port;
    }

    internal void SetParts(int id,int mask)
    {
        ref var seat=ref _ground![id];
        seat.Broken=mask;
        var losses=new PartRules.Losses(BitOperations.PopCount((uint)mask&48),
            BitOperations.PopCount((uint)mask&12),seat.Missing(Part.Backpack));
        seat.Walk=(float)losses.Walk;
        seat.Turn=(float)losses.Turn;
        seat.Thrust=(float)losses.Thrust;
        seat.Attack=(float)losses.Attack;
        seat.DpLimit=Kits[Units[id].Design].DpMax*(float)losses.Dp;
        if (seat.Missing(Part.LeftArm)) Units[id].Shield=0;
        if (seat.Missing(Part.Head)) seat.Secondary.Burst=0;
        if (seat.ArmDisabled)
        {
            seat.Primary.Burst=0;
            seat.Stage=seat.SwingUntil=0;
        }
    }

    internal void GroundHit(int i,Vector2 point,Vector2 direction,float damage,float dp,float modifier=1)
    {
        ref var u=ref Units[i];
        float before=u.Hp;
        if (before<=0) return;
        ApplyDamage(i,point,-direction,damage,0);
        if (u.Hp>=before || u.Hp<=0) return;
        ref var state=ref _ground![i];
        state.RecoverDP=Tick+180;
        state.Dp+=dp;
        if (state.Dp>=state.DpLimit)
        {
            state.Stun=Tick+24;
            state.Dp=0;
            state.Stage=state.SwingUntil=0;
            state.CommandUntil=0;
        }
        var kit=Kits[u.Design];
        var stress=PartRules.Stress.Apply(before-u.Hp,modifier,before,kit.Strength);
        if (!stress.Exceeds(1.1) || !stress.Exceeds(.9+Next()*.2)) return;
        int bit=1<<(int)(Next()*(int)Part.Other);
        if (!PartRules.Breakable((kit.Parts&bit)!=0,(state.Broken&bit)!=0,false,false,false,true)) return;
        SetParts(i,state.Broken|bit);
        Breaks++;
    }
}
