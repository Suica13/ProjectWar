using System;
using System.Collections.Generic;
using System.Numerics;
using ProjectWar.Battle;

namespace ProjectWar.Fleet;

// A human occupies one seat in the same spatial and projectile indices.
// Its transform and gun come from the action controller; Step never drives it.
public sealed partial class FleetBattle
{
    internal struct GroundSeat
    {
        internal Vector2 Home;
        internal int Spawn, Grace, Stun, Target, Shots, Generation, RecoverDP;
        internal GroundWeapon Primary, Secondary;
        internal int Broken, Stage, StageStart, StageHitA, StageHitB, StageHits;
        internal float Attack, Walk, Turn, Thrust, DpLimit;
        internal int BuffEnd, BuffReady, TackleReady, BladeReady;
        internal bool Missing(PartRules.Part part) => (Broken & 1 << (int)part)!=0;
        internal bool ArmDisabled => Missing(PartRules.Part.RightArm);
        internal bool Swinging => Stage>0;
        internal float Dp, ThreatAt;
        internal Vector2 ThreatRay, Command;
        internal int CommandUntil, NoFireUntil, EvadeUntil, SwingUntil;
        internal bool Powered, Lunge;
    }

    internal readonly record struct IncomingRound(int Owner, Vector2 Contact, Vector2 Direction, int Stage=-1);
    internal readonly List<IncomingRound> Incoming = new(8);
    internal GroundSeat[]? _ground;
    internal int Pilot { get; private set; } = -1;
    internal readonly int[] Losses = new int[2];
    internal readonly GroundKit[] Kits = new GroundKit[6];
    internal const int RepairTicks = 180;
    internal float Seconds => Tick * Dt;

    private void InitGround()
    {
        Pilot = 0;
        _ground = new GroundSeat[Units.Length];
        for (int k=2;k<=3;k++) Kits[k]=new GroundKit(Designs[k].Guns[0]);
        for (int i = 0; i < Units.Length; ++i)
        {
            ref var unit = ref Units[i];
            int team = unit.Fleet / FriendlyWings;
            int n = i % (Units.Length/2);
            // Two rows per side on nine separated fronts. Leave a lane for the GM.
            int cell = n < 12 ? 4 : (n-12)/11;
            if (n >= 12 && cell >= 4) cell++;
            int j = n < 12 ? n : (n-12)%11;
            Vector2 hub = new((cell%3-1)*2820, (cell/3-1)*2280);
            int sign = (team == 0 ? -1 : 1) * (cell%3 == 1 ? 1 : -1);
            float x = 390 + 218*(j/6) + 34*((j*7+cell)%4);
            float y = (j%6-2.5f)*262 + 102*(j/6);
            if (cell == 4 && team == 0 && Math.Abs(y)<210) y = MathF.CopySign(220+96*(j/6),y);
            unit.Angle = sign == 1 ? MathF.PI : 0;
            unit.Position = _ground[i].Home = i == 0 ? new(-410,0) : hub + new Vector2(x*sign,y);
            InitSeat(i);
        }
    }

    internal void InitSeat(int id)
    {
        ref var u=ref Units[id];
        ref var seat=ref _ground![id];
        var kit=Kits[u.Design];
        seat.Primary=new GroundWeapon(kit.Main);
        seat.Primary.Time=new WeaponTimes(id%31*Dt,0,0,false);
        seat.Secondary=kit.Sub==null ? default : new GroundWeapon(kit.Sub);
        SetParts(id,0);
    }

    internal void LoseGroundSeat(int i)
    {
        ref var state = ref _ground![i];
        if (state.Spawn != 0) return;
        state.Spawn = Tick + RepairTicks;
        Losses[Units[i].Fleet/FriendlyWings]++;
    }

    internal void Respawn(int i)
    {
        ref var seat = ref _ground![i];
        ref var u = ref Units[i];
        var spec = Designs[u.Design];
        seat = new GroundSeat { Home=seat.Home, Grace=Tick+60, Generation=seat.Generation+1, Shots=seat.Shots };
        u.Hp = spec.Health;
        u.Shield = spec.Shield;
        float side = MathF.Sign(seat.Home.X - MathF.Round(seat.Home.X / 2820) * 2820);
        u.Angle = side > 0 ? MathF.PI : 0;
        u.Position = seat.Home + new Vector2(side*280,0);
        u.Velocity = default;
        InitSeat(i);
    }

    private void PrepareGround()
    {
        Incoming.Clear();
        for (int i=0; i<Units.Length; i++)
        {
            if (i == Pilot) continue;
            ref var state = ref _ground![i];
            if (state.Spawn > 0 && state.Spawn <= Tick) Respawn(i);
            ref var u = ref Units[i];
            if (u.Hp <= 0) continue;
            if (state.Dp>0 && state.RecoverDP<=Tick) state.Dp=Math.Max(0,state.Dp-500*Dt);
            var spec=Kits[u.Design];
            state.Primary.Advance(spec.Main);
            if (spec.Sub!=null) state.Secondary.Advance(spec.Sub);
        }
        IndexUnits();
    }

    internal bool CanTake(int i) => i>=0 && i<Units.Length/2 && i!=Pilot && Units[i].Hp>0 &&
        _ground![i].Spawn==0 && _ground[i].EvadeUntil<=Tick;

    internal bool Transfer(int index)
    {
        if (!CanTake(index) || Units[Pilot].Hp<=0) return false;
        Pilot = index;
        return true;
    }

    internal int Nearest(Vector2 point, int team, float radius, float reach)
    {
        float best = radius*radius;
        int result=-1;
        for (int i=0; i<Units.Length; ++i)
        {
            ref var u = ref Units[i];
            if (i==Pilot || u.Hp<=0 || u.Fleet/FriendlyWings!=team ||
                (team==0 && !CanTake(i)) ||
                Vector2.DistanceSquared(u.Position,Units[Pilot].Position)>reach*reach) continue;
            float distance = Vector2.DistanceSquared(u.Position, point);
            if (distance >= best) continue;
            best = distance;
            result = i;
        }
        return result;
    }

    internal int Intersect(Vector2 origin, Vector2 ray, float distance, out float travel)
    {
        int hit=-1;
        travel=distance;
        for (int k=_impacts.First(origin,0); k>=0; k=_impacts.Links[k].Next)
        {
            int i = _impacts.Links[k].Unit;
            ref var u = ref Units[i];
            if (u.Hp<=0) continue;
            float t = Entry(origin-u.Position,ray,40,0,u.Angle);
            if (t>travel || (t==travel && hit>=0 && i>hit)) continue;
            hit=i;
            travel=t;
        }
        return hit;
    }

}
