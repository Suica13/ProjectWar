using System;
using Godot;
using ProjectWar.Battle;
using Dict = Godot.Collections.Dictionary;

namespace ProjectWar.Fleet;

public partial class GmDirector
{
    private static float Num(Dict data,string k,float fallback=0) =>
        data.TryGetValue(k,out var v) ? v.AsSingle() : fallback;
    private static int Ticks(double seconds) => (int)Math.Round(seconds/FleetBattle.Dt);
    private float Left(int until) => Math.Max(0,until-tick)*FleetBattle.Dt;

    // The catalog supplies model geometry. Godot's loadout compiler supplies
    // final magazine sizes, override values, shot offsets and recovery clocks.
    private static FleetBattle.GroundGun CompileGun(Dict d,Mount baseGun,bool sub)
    {
        var times=Array.ConvertAll(d["times"].AsFloat64Array(),v=>(float)v);
        var mount=baseGun with {
            Times=times, Cooldown=Num(d,"cooldown"), Reload=Num(d,"reload"),
            Speed=Num(d,"speed"), Range=Num(d,"range"), Damage=Num(d,"damage"),
            Spread=Num(d,"spread"), Kind=Num(d,"heat")>0 ? RoundKind.Beam : RoundKind.Shell
        };
        if (sub) mount=mount with { Barrels=[new(new(26,7.8f),-15.6f)], Pivot=default, Yellow=false };
        return new(mount,d["capacity"].AsInt32(),d["reserve"].AsInt32(),d["direct"].AsBool(),
            Num(d,"heat"),Num(d,"recovery"),Num(d,"hot"),Num(d,"dp"),Num(d,"stress",1));
    }

    private void CompileKit(int k,Dict data)
    {
        using var unit=data["unit"].AsGodotDictionary();
        using var duel=unit["duel"].AsGodotDictionary();
        using var primary=data["primary"].AsGodotDictionary();
        using var secondary=data["secondary"].AsGodotDictionary();
        using var blade=data["blade"].AsGodotDictionary();
        using var cfg=blade["tuning"].AsGodotDictionary();
        using var combos=blade["combos"].AsGodotArray();
        var design=_battle.Designs[k];
        var main=CompileGun(primary,design.Guns[0],false);
        design.Guns[0]=main.Mount;
        _battle.Designs[k]=design with { Health=Num(data,"hp"),Shield=Num(data,"shield") };
        _battle.Kits[k]=new(main.Mount) {
            Main=main, Sub=secondary.Count==0 ? null : CompileGun(secondary,main.Mount,true),
            Strength=Num(data,"strength",100), Parts=data["parts"].AsInt32(), DpMax=Num(duel,"dpMax",1000)
        };
        var drive=new MotorFrame.DriveTable([],[],false,true,false,0,
            Num(duel,"boostFuelStartUse",20),Num(unit,"boostCapacity",100),false,false,false,
            -1,0,Num(duel,"boostFuelUsePerSecond",10),Num(duel,"boostRecoverSpeed",25),
            Num(duel,"boostOverHeatRecoverSpeed",35));
        var stages=new FleetBattle.Slash[combos.Count];
        for(int i=0;i<stages.Length;i++)
        {
            using var stage=combos[i].AsGodotDictionary();
            float end=Num(stage,"hitEnd",.44f);
            float strikes=Num(stage,"strikes",1);
            float damage=Num(blade,"damage",Num(blade,"damagePerShot"));
            if (stage.TryGetValue("damageComponents",out var components))
            {
                using var values=components.AsGodotDictionary();
                damage=0;
                foreach(var pair in values) damage+=pair.Value.AsSingle();
            }
            stages[i]=new(Ticks(Num(stage,"hitStart",.24f)),Ticks(end),Ticks(end+.08),
                Ticks(Num(stage,"animationDuration",1.2f)),Math.Min(2,(int)Num(stage,"maxTargets",2)),
                (Num(cfg,"range",140)*1.35f+32)*.81f*Num(stage,"sweepScale",1)+38,
                damage*strikes,Num(stage,"dpDamage")*strikes,Num(stage,"partBreakMultiplierPercent",100)*.01f,
                Num(stage,"additionalMovementBaseDistance")*26,Ticks(Num(stage,"additionalMovementStart")),
                Ticks(Num(stage,"additionalMovementEnd")),Mathf.DegToRad(Num(stage,"additionalMovementDirection")),
                1+Num(stage,"boostLungeSpeedPercent",50)*.01f);
        }
        _tactics.Teams[k-2]=new(drive,Num(data,"boost"),Num(data,"evade"),stages,
            Ticks(Num(blade,"recovery",1)),Num(blade,"boostLungeHeat",10));
    }
}
