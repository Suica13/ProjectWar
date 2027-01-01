using System;
using System.Numerics;
using ProjectWar.Battle;

namespace ProjectWar.Fleet;

// Actions consume already-resolved targets. No per-unit scene, targeting
// nodes or scripts. Only loadout setup reads Godot data (in GmDirector).
internal sealed class GmTactics(FleetBattle sim, int depth)
{
    internal readonly record struct Loadout(MotorFrame.DriveTable Drive, float Boost, float EvadeCost,
        FleetBattle.Slash[] Stages, int Recovery, float LungeHeat);
    internal readonly Loadout[] Teams = new Loadout[3];
    internal readonly record struct BoostBuff(int Duration,int Cooldown,double Use,double Regen);
    internal BoostBuff Buff;
    internal struct State
    {
        internal int Life, RushEnd;
        internal double Heat;
        internal bool Exhausted;
    }
    internal readonly State[] States = new State[sim.Units.Length];
    internal int Evades, Thrusts, Swings, Chains, Contacts, FinishHits, Modifiers;
    internal bool Avoid => depth>=1;

    internal void Tick()
    {
        if (!Avoid) return;
        int now=sim.Tick;
        for (int i=0; i<States.Length; ++i)
        {
            ref var u=ref sim.Units[i];
            if (u.Hp<=0 || i==sim.Pilot) continue;
            ref var seat=ref sim._ground![i];
            ref var state=ref States[i];
            if (state.Life!=seat.Generation) state=new State { Life=seat.Generation };
            ref readonly var spec=ref Teams[u.Design-2];
            bool rolling=seat.EvadeUntil>now;
            bool stunned=seat.Stun>now;
            bool busy=seat.NoFireUntil>now || seat.Swinging;
            if (depth>=3 && !busy && !stunned && seat.BuffReady<=now &&
                state.Heat>=spec.Drive.Capacity*.4 && seat.Target>=0)
            {
                seat.BuffEnd=now+Buff.Duration;
                seat.BuffReady=seat.BuffEnd+Buff.Cooldown;
                Modifiers++;
            }
            bool enhanced=seat.BuffEnd>now;
            double use=enhanced ? Buff.Use : 1;
            double regen=seat.Thrust*(enhanced ? Buff.Regen : 1);
            float speed=spec.Boost*seat.Thrust;
            bool vanguard = i%100%11==1;
            if (!rolling && !busy && seat.ThreatAt>now && !state.Exhausted && state.RushEnd<=now)
            {
                Vector2 ray=seat.ThreatRay;
                Vector2 side=new(-ray.Y,ray.X);
                if (Vector2.Dot(side,u.Velocity)<0) side=-side;
                if (spec.EvadeCost>0)
                {
                    state.Heat=Math.Min(spec.Drive.Capacity,state.Heat+spec.EvadeCost);
                    seat.Stun=0;
                    seat.Dp=0;
                    seat.CommandUntil=seat.EvadeUntil=seat.NoFireUntil=now+42;
                    rolling=busy=true;
                    stunned=false;
                    Evades++;
                }
                else if (!stunned)
                {
                    state.Heat+=spec.Drive.StartCost*use;
                    seat.CommandUntil=state.RushEnd=now+18;
                    Thrusts++;
                }
                if (!stunned) seat.Command=side*speed;
                seat.ThreatAt=0;
            }
            bool thrust=!stunned && now<state.RushEnd;
            if (state.Heat>0 || thrust || state.Exhausted)
                spec.Drive.UpdateHeat(FleetBattle.Dt,ref state.Heat,ref thrust,ref state.Exhausted,
                    false,false,false,rolling,true,false,use,regen);
            if (!thrust && state.RushEnd>now)
            {
                state.RushEnd=now;
                seat.CommandUntil=now;
            }
            seat.Powered=thrust || rolling;
            if (depth<2) continue;
            if (stunned || seat.ArmDisabled) continue;
            if (seat.Swinging)
            {
                int index=seat.Stage-1;
                ref readonly var slash=ref spec.Stages[index];
                sim.SlashMotion(i,slash);
                int age=now-seat.StageStart;
                if (age>=slash.Start && age<=slash.End)
                {
                    int hits=sim.Sweep(i,slash);
                    Contacts+=hits;
                    if (index==spec.Stages.Length-1) FinishHits+=hits;
                }
                if (index+1<spec.Stages.Length && age>=slash.Chain)
                {
                    sim.BeginSlash(i,index+1,spec.Stages[index+1],false);
                    Chains++;
                }
                else if (age>=slash.Duration)
                {
                    seat.Stage=0;
                    seat.BladeReady=now+spec.Recovery;
                    seat.NoFireUntil=now+12;
                }
                continue;
            }
            if (busy || seat.BladeReady>now || (now+i)%5!=0 || seat.Primary.Running || seat.Secondary.Running) continue;
            int enemy=seat.Target;
            if (enemy<0 || sim.Units[enemy].Hp<=0) continue;
            Vector2 offset=sim.Units[enemy].Position-u.Position;
            float d2=offset.LengthSquared();
            ref readonly var first=ref spec.Stages[0];
            if (d2>first.Reach*first.Reach)
            {
                if (vanguard && d2<1500*1500 && (!seat.Primary.Usable || state.RushEnd>now || d2<640*640))
                {
                    if (!thrust && !state.Exhausted)
                    {
                        state.RushEnd=now+120;
                        state.Heat=Math.Min(spec.Drive.Capacity,state.Heat+spec.Drive.StartCost*use);
                        Thrusts++;
                    }
                    seat.Command=Vector2.Normalize(offset)*(state.Exhausted ? sim.Designs[u.Design].Speed*seat.Walk : speed);
                    seat.CommandUntil=now+6;
                }
                continue;
            }
            if (Vector2.Dot(offset,FleetBattle.Direction(u.Angle))<.55f*MathF.Sqrt(d2)) continue;
            if (thrust)
            {
                state.Heat=Math.Min(spec.Drive.Capacity,state.Heat+spec.LungeHeat*use);
                state.Exhausted=state.Heat>=spec.Drive.Capacity;
            }
            state.RushEnd=now;
            sim.BeginSlash(i,0,first,thrust);
            Swings++;
        }
    }
}
