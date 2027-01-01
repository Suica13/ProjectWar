using System;
using ProjectWar.Battle;
using Dict = Godot.Collections.Dictionary;

namespace ProjectWar.Fleet;

public partial class GmDirector
{
    // Only run at hand-off. During play all non-pilot clocks are advanced in
    // FleetBattle, even for seats that have previously been human-controlled.
    private static double[] Clock(in FleetBattle.GroundWeapon w) =>
        [w.Feed.Rounds,w.Feed.Reserve,w.Time.Ready,w.Time.Reload,w.Time.Heat,w.Time.Locked ? 1 : 0,
            w.Burst,w.Running ? w.Due : 0,w.Barrel];

    private static void SaveClock(ref FleetBattle.GroundWeapon w,double[] values)
    {
        w.Feed=w.Feed with { Rounds=(int)values[0], Reserve=(int)values[1] };
        w.Time=new WeaponTimes(values[2],values[3],values[4],values[5]!=0);
        w.Burst=(int)values[6];
        w.Due=(float)values[7];
        w.Barrel=(int)values[8];
    }

    public Dict inspect_seat(int i)
    {
        ref readonly var s=ref Seat(i);
        return new Dict {
            ["main"]=Clock(s.Primary), ["sub"]=Clock(s.Secondary), ["broken"]=s.Broken,
            ["dp_delay"]=Left(s.RecoverDP), ["tackle"]=Left(s.TackleReady), ["blade"]=Left(s.BladeReady),
            ["buff"]=Left(s.BuffEnd), ["cooldown"]=Left(s.BuffReady),
            ["stage"]=s.Stage, ["age"]=s.Stage==0 ? 0 : Math.Max(0,tick-s.StageStart-1)*FleetBattle.Dt,
            ["hits"]=s.StageHits switch { 1=>new int[]{s.StageHitA}, 2=>new int[]{s.StageHitA,s.StageHitB}, _=>Array.Empty<int>() },
            ["lunge"]=s.Lunge
        };
    }

    public bool transfer(int next,Dict data)
    {
        int old=pilot;
        int stage=data["stage"].AsInt32();
        var stages=_tactics.Teams[kit(old)].Stages;
        if (stage<0 || stage>stages.Length || !_battle.Transfer(next)) return false;
        ref var s=ref Seat(old);
        SaveClock(ref s.Primary,data["main"].AsFloat64Array());
        SaveClock(ref s.Secondary,data["sub"].AsFloat64Array());
        s.BuffEnd=tick+Ticks(Num(data,"buff"));
        s.BuffReady=tick+Ticks(Num(data,"cooldown"));
        s.BladeReady=tick+Ticks(Num(data,"blade"));
        s.TackleReady=tick+Ticks(Num(data,"tackle"));
        s.RecoverDP=tick+Ticks(Num(data,"dp_delay"));
        s.Stage=s.SwingUntil=s.CommandUntil=s.NoFireUntil=s.EvadeUntil=s.Stun=0;
        s.ThreatAt=0;
        s.Powered=false;
        if (stage!=0)
        {
            _battle.BeginSlash(old,stage-1,stages[stage-1],data["lunge"].AsBool());
            int elapsed=Ticks(Num(data,"age"))+1;
            s.StageStart=tick-elapsed;
            s.SwingUntil-=elapsed;
            int[] hits=data["hits"].AsInt32Array();
            s.StageHits=Math.Min(2,hits.Length);
            if (s.StageHits>0) s.StageHitA=hits[0];
            if (s.StageHits>1) s.StageHitB=hits[1];
        }
        _battle.SetParts(old,data["broken"].AsInt32());
        _tactics.States[old]=new GmTactics.State {
            Life=s.Generation, Heat=Num(data,"boost"), Exhausted=data["exhausted"].AsBool()
        };
        _frame.Copy(_battle);
        return true;
    }
}
