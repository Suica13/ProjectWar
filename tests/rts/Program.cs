using System;
using System.Diagnostics;
using System.IO;
using System.Numerics;
using ProjectWar.Fleet;

static void Expect(bool ok, string msg)
{
    if (!ok) throw new InvalidOperationException(msg);
}
var field = FleetCatalog.Read(File.ReadAllText,groundSquads:true);
var exercise = new FleetBattle(field,200,groundSquads:true);
Expect(exercise.GunCount==200 && exercise.Pilot==0, "Ground ownership");
// Deliberately test incoming, receding, occluded, grazing and short-lived rounds.
var lane = new FleetBattle(field,200,groundSquads:true);
var bow = lane.Units[100].Position;
lane.Units[101].Position=bow+new Vector2(92,0);
lane.Step();
Expect(lane.Forecast(bow-new Vector2(140,0),Vector2.UnitX,1800,700,0)==100,"First blocker");
Expect(lane._ground![101].ThreatAt==0 && lane._ground[100].ThreatAt>0,"Threat leaked past blocker");
Expect(lane.Forecast(bow-new Vector2(140,0),-Vector2.UnitX,1800,300,0)<0,"Receding round");
Expect(lane.Forecast(bow-new Vector2(140,80),Vector2.UnitX,1800,300,0)<0,"Grazing round");
Expect(lane.Forecast(bow-new Vector2(140,0),Vector2.UnitX,1800,75,0)<0,"Expired round");
for(int k=2;k<=3;k++)
    exercise.Kits[k].Main=exercise.Kits[k].Main with { Reserve=k==2 ? 7 : 9 };
for (int i=0;i<200;i++) exercise.InitSeat(i);
bool reloaded=false, empty=false;
for(int step=0;step<1800;step++)
{
    exercise.Step();
    for(int i=1;i<200;i++)
    {
        ref var seat=ref exercise._ground![i];
        if (seat.Generation>0) continue;
        var gun=seat.Primary.Feed;
        int total=field[i<100?2:3].Guns[0].Magazine+(i<100?7:9);
        Expect(gun.Rounds>=0 && gun.Reserve>=0 && seat.Shots+gun.Rounds+gun.Reserve==total,"Ammo accounting");
        reloaded |= gun.Reserve==0 && gun.Rounds>0;
        empty |= gun.Reserve==0 && gun.Rounds==0;
    }
}
Expect(reloaded && empty && exercise._ground![0].Shots==0,"Finite reload or pilot control");
Console.WriteLine($"Ground finite ammo PASS shots={exercise.Fired} lost={exercise.Lost}");
// A damaged gun arm forces the secondary. Losing the head prevents
// the vulcan from finishing its burst. Re-spawn resets both feeds.
var parts=new FleetBattle(field,200,groundSquads:true);
var kit=parts.Kits[2];
var pulse=kit.Main with { Direct=true, Capacity=0, Reserve=6, Heat=30, Recovery=7.5f, HotRecovery=10 };
var beam=new FleetBattle.GroundWeapon(pulse);
for(int i=0;i<4;i++) beam.Spend(pulse);
Expect(beam.Time.Locked && !beam.Usable && beam.Feed.Reserve==2,"Thermal lock");
for(int i=0;i<300;i++) beam.Advance(pulse);
Expect(beam.Time.Locked && Math.Abs(beam.Time.Heat-50)<.01,"Hot recovery rate");
for(int i=0;i<301;i++) beam.Advance(pulse);
Expect(beam.Usable && !beam.Time.Locked && beam.Feed.Reserve==2,"Thermal unlock");
kit.Sub=kit.Main with { Capacity=16,Reserve=80,Mount=kit.Main.Mount with { Times=[0,.1f] } };
parts.InitSeat(1);
ref var seat1=ref parts._ground![1];
seat1.Target=100;
parts.Units[100].Position=parts.Units[1].Position+Vector2.UnitX*140;
parts.Units[1].Angle=0;
parts.SetParts(1,8|16|2);
parts.FireGround(1);
Expect(parts.SubShots==1 && seat1.Secondary.Feed.Rounds==15 && seat1.Secondary.Running,"Arm loss fallback");
Expect(seat1.Walk==.9f && seat1.Turn==.85f && seat1.Thrust==.75f && seat1.Attack==.9f,"Damage penalties");
parts.SetParts(1,seat1.Broken|1);
parts.FireGround(1);
Expect(parts.SubShots==1 && !seat1.Secondary.Running,"Broken vulcan");
parts.Respawn(1);
Expect(seat1.Broken==0 && seat1.Secondary.Feed.Rounds==16 && seat1.Walk==1,"Parts after respawn");
var duelStage=new FleetBattle.Slash(0,8,12,24,2,170,1000,100,0,0,0,0,0,1);
var close=new FleetBattle(field,200,groundSquads:true);
for(int i=0;i<200;i++) if(i!=1 && i!=100) close.Units[i].Hp=0;
close.Units[1].Position=new(0,0);
close.Units[1].Angle=0;
close.Units[100].Position=new(80,0);
close.Units[100].Shield=0;
close.Step();
var beforeHp=close.Units[100].Hp;
for(int stage=0;stage<2;stage++)
{
    close.BeginSlash(1,stage,duelStage,false);
    Expect(close.Sweep(1,duelStage)==1 && close.Sweep(1,duelStage)==0,"Repeated melee damage");
}
Expect(close.Units[100].Hp==beforeHp-2000,"Second strike missing");
close.SetParts(1,8);
Expect(!close._ground![1].Swinging,"Broken arm failed to cancel attack");
Console.WriteLine("PASS thermal lock, secondary fallback, part penalties, respawn and combo deduplication");
// Compare identical trajectories. Do not let dodge decisions change the
// workload in the isolated price measurement. Alternate order after warmup.
static (int shots,int hits,int forecasts,int candidates,double us) SweepCost(Design[] field,bool forecast)
{
    var sim=new FleetBattle(field,200,groundSquads:true) { PredictThreats=forecast };
    int decisions=0;
    sim.GroundActions=()=>decisions++;
    for (int i=0;i<360;i++) sim.Step();
    int a=sim.Forecasts,b=sim.Candidates;
    long time=Stopwatch.GetTimestamp();
    for (int i=0;i<1200;i++) sim.Step();
    double us=Stopwatch.GetElapsedTime(time).TotalMicroseconds/1200;
    Expect(decisions==1560,"One AI pass per tick");
    return (sim.Fired,sim.Hits,sim.Forecasts-a,sim.Candidates-b,us);
}
for(int round=0;round<4;round++)
{
    var a=SweepCost(field,round%2==0);
    var b=SweepCost(field,round%2!=0);
    if(round%2==0) (a,b)=(b,a);
    Expect(a.shots==b.shots && a.hits==b.hits && a.forecasts==0 && b.forecasts>0,"Forecast perturbed trajectory");
    Console.WriteLine($"Forecast {round} identical fire/hits={a.shots}/{a.hits} us/tick off={a.us:F2} on={b.us:F2} queries={b.forecasts} candidates={b.candidates}");
}
var designs = FleetCatalog.Read(File.ReadAllText);
Expect(designs[0].Guns.Length == 16 && designs[1].Guns.Length == 8, "Ship battery count");
Expect(designs[0].Guns[0].Cooldown == 7 && designs[0].Guns[6].Times.Length == 10, "Battery timing");
Expect(designs[2].Guns[0].Magazine == 30 && designs[3].Guns[0].Magazine == 25, "MS magazines");
Expect(FleetBattle.Entry(new(-75,0),Vector2.UnitX,20,0,0)==55, "Swept hit");
Expect(float.IsInfinity(FleetBattle.Entry(new(-75,30),Vector2.UnitX,20,0,0)), "Miss");
Expect(FleetBattle.Entry(new(-75,0),Vector2.UnitX,20,25,0)==30, "Hull bow");
Expect(Math.Abs(FleetBattle.Entry(new(-75,0),Vector2.UnitX,20,25,MathF.PI/2)-55)<.01, "Hull side");
var normal = new FleetBattle(designs,280);
Expect(normal.Alive(0)==28 && normal.Alive(7)==42, "Fleet composition");
var carriers = FleetCatalog.Read(File.ReadAllText,true);
Expect(carriers[0].Guns.Length==21 && carriers[1].Guns.Length==27, "Unique carrier stations");
Expect(carriers[0].Guns[0].Barrels.Length==3 && carriers[0].Guns[0].Times.Length==6,"Triple barrels share one salvo");
Expect(MathF.Abs(carriers[0].Guns[0].Arc - 2*MathF.PI/3)<.001f,"Arc from hull");
Expect(FleetBattle.Traverse(1.5f,-1.5f,1.6f)<1.5f,"Traverse constrained");
Expect(FleetBattle.Traverse(3.1f,-3.1f,MathF.PI)<-3.1f,"Full rotation crosses the seam by the short route");
var guided = new FleetBattle.Projectile { Ray=Vector2.UnitX, TurnStep=.05f, TrackUntil=90 };
Expect(FleetBattle.Guide(ref guided,89,Vector2.UnitY,true) && Math.Abs(guided.Ray.Y-MathF.Sin(.05f))<.0001f,"Guidance turn limit");
Expect(!FleetBattle.Guide(ref guided,90,Vector2.UnitY,true),"Guidance expires");
guided.TrackUntil=90;
Expect(!FleetBattle.Guide(ref guided,0,Vector2.UnitY,false) && !FleetBattle.Guide(ref guided,1,Vector2.UnitY,true),"No target revival");
// Apply impacts to the same damage path used by ray hits in the live scene.
var damage = new FleetBattle(designs,280);
ref var gm = ref damage.Units[4];
var incoming = new FleetBattle.Projectile { Team=1, Ray=Vector2.UnitX, Damage=1000 };
Expect(gm.Design==2 && gm.Shield==8000,"Shield loaded from unit data");
float initialHp = gm.Hp;
damage.ResolveHit(in incoming,4,gm.Position);
Expect(gm.Shield==8000 && gm.Hp==initialHp-1000,"Stern unprotected");
incoming.Ray = -Vector2.UnitX;
incoming.Damage = 9000;
damage.ResolveHit(in incoming,4,gm.Position);
Expect(gm.Shield==0 && gm.Hp==initialHp-2000 && damage.ShieldBlocks==1,"Shield breaks and spills once");
incoming.Blast=160;
incoming.Inner=50;
incoming.Edge=.2f;
incoming.Damage=1000;
Expect(FleetBattle.BlastScale(in incoming,51)==.2f && FleetBattle.BlastScale(in incoming,161)==0,"Native splash");
incoming.SmoothEdge=true;
Expect(Math.Abs(FleetBattle.BlastScale(in incoming,105)-.6f)<.0001f,"Interpolated splash");
ref var neighbor = ref damage.Units[5];
float secondary = neighbor.Hp+neighbor.Shield;
damage.ResolveHit(in incoming,4,gm.Position);
Expect(gm.Hp==initialHp-3000 && damage.SplashHits>0 && neighbor.Hp+neighbor.Shield<secondary,"No double hit / nearby splash");
var modules = new FleetBattle(carriers,0,false,true);
var primary = carriers[0].Guns[0];
var contact = modules.Units[0].Position+primary.Pivot;
Expect(primary.Durability==15000 && primary.Transfer==1,"Authored mount HP and transfer");
incoming.Blast=0;
incoming.Damage=primary.Durability;
modules.ResolveHit(in incoming,0,contact);
modules.ResolveHit(in incoming,0,contact);
Expect(modules.LostGuns==1 && modules.Guns[0].Damage==1 && modules.Units[0].Hp==carriers[0].Health-30000,"One disabled mount");
for (int t=0;t<600;t++) modules.Step();
Expect(modules.Guns[0].Barrel==0 && modules.Fired>0,"Disabled mount never fires");
Console.WriteLine("PASS guidance, turret arcs, local damage, shield coverage, splash");
var route = new FleetBattle(carriers,0,false,true);
var from = route.Units[0].Position;
route.GiveOrder(new(0,OrderKind.Append,from+new Vector2(110,0)));
route.GiveOrder(new(0,OrderKind.Append,from+new Vector2(310,180)));
route.GiveOrder(new(0,OrderKind.Focus,Target:route.Flagships[4]));
var published = new FleetFrame(route);
Expect(published.Pending[0]==1 && published.Waypoints[0]==from+new Vector2(310,180),"Queued route publication");
for (int t=0;t<100;t++) route.Step();
Expect(route.Pending(0).IsEmpty && route.OrderAt(0)==published.Waypoints[0] && route.Focus[0]==route.Flagships[4],"Go through a waypoint without dropping fire control");
for (int j=0;j<16;j++) route.GiveOrder(new(0,OrderKind.Append,new Vector2(500,j*50)));
Expect(route.Pending(0).Length==FleetBattle.MaxWaypoints-1,"Queue bounded");
route.GiveOrder(new(0,OrderKind.Navigate,new Vector2(200,-400)));
Expect(route.Pending(0).IsEmpty && route.OrderAt(0)==new Vector2(200,-400),"Replace plotted route");
route.GiveOrder(new(0,OrderKind.Append,Vector2.Zero));
route.GiveOrder(new(0,OrderKind.Hold));
Expect(route.Pending(0).IsEmpty && route.Focus[0]>=0,"Hold only clears course");
var duel = new FleetBattle(carriers,0,false,true);
Expect(duel.Alive(0)==1 && duel.Reserve[0]==12 && duel.Reserve[4]==8, "One ship per captain");
var start = duel.Units[0].Position;
var waypoint = start + new Vector2(800,300);
duel.GiveOrder(new(0, OrderKind.Navigate,waypoint));
duel.GiveOrder(new(0, OrderKind.Focus,Target:duel.Flagships[1]));
Expect(duel.Focus[0]==-1,"Ignore friendly targets");
duel.GiveOrder(new(0, OrderKind.Focus,Target:duel.Flagships[4]));
Expect(duel.OrderAt(0)==waypoint && duel.Focus[0]==duel.Flagships[4] && duel.OrderAt(1)==null,"Independent orders");
duel.GiveOrder(new(0,OrderKind.Launch));
for(int t=0;t<100;t++) duel.Step();
Expect(duel.Units[0].Position.X>start.X && duel.Reserve[0]==9,"Helm and launch");
duel.GiveOrder(new(0,OrderKind.Hold));
duel.GiveOrder(new(0,OrderKind.ClearFocus));
Expect(duel.Focus[0]==-1 && duel.OrderAt(0)!=waypoint,"Clear orders");
duel.GiveOrder(new(0,OrderKind.Launch));
for (int t=0;t<120;t++) duel.Step();
Expect(duel.Reserve[0]==9 && duel.Units[0].Velocity.Length()<4, "Stop and suspend launch");
for(int f=4;f<8;f++) duel.Units[duel.Flagships[f]].Hp=0;
duel.Step();
Expect(duel.Result==Outcome.Victory, "All enemy flagships destroyed");
int end=duel.Tick;
duel.Step();
Expect(duel.Tick==end, "Final snapshot stable");
Console.WriteLine("PASS captain orders, route, publication, movement, target, hangar, victory");
for (int t=0;t<900;t++) normal.Step();
Expect(normal.Hits>0 && normal.Lost>0, "Live combat");
int survivors=0;
for (int i=0;i<8;i++) survivors+=normal.Alive(i);
Expect(survivors+normal.Lost==280, "Death accounting");
Console.WriteLine($"PASS 15s live battle | shots {normal.Fired} hits {normal.Hits} lost {normal.Lost}");
var live = new FleetBattle(carriers,0,false,true);
live.GiveOrder(new(0,OrderKind.Navigate,new(-450,-650)));
live.GiveOrder(new(0,OrderKind.Focus,Target:live.Flagships[4]));
live.GiveOrder(new(0,OrderKind.Launch));
int shipShots=0;
for(int t=0;t<60*300 && live.Result==Outcome.Fighting;t++) live.Step();
for(int i=0;i<8;i++)
{
    ref var ship=ref live.Units[live.Flagships[i]];
    for(int j=0;j<carriers[ship.Design].Guns.Length;j++) shipShots+=live.Guns[ship.FirstGun+j].Barrel;
}
Console.WriteLine($"CAPTAINS time={live.Tick/60f:F1}s result={live.Result} shipShots={shipShots} broken={live.LostGuns} losses={live.Lost} hp={live.Units[0].Hp:F0}");
Expect(live.Result!=Outcome.Fighting && shipShots>0 && live.LostGuns>0,"Real captain engagement and terminal state");
int shields=0, blasts=0, disabled=0;
foreach (int count in new[]{100,280,300,500,1000})
{
    var world = new FleetBattle(designs,count,true);
    for (int i=0;i<300;i++) world.Step();
    double[] ms = new double[1800];
    int shots=world.Fired, hits=world.Hits;
    long heap = GC.GetAllocatedBytesForCurrentThread();
    double sum=0;
    for (int i=0;i<ms.Length;i++)
    {
        long startTick=Stopwatch.GetTimestamp();
        world.Step();
        ms[i]=Stopwatch.GetElapsedTime(startTick).TotalMilliseconds;
        sum+=ms[i];
    }
    long allocated=GC.GetAllocatedBytesForCurrentThread()-heap;
    Array.Sort(ms);
    Expect(world.Fired>shots && world.Hits>hits,"Combat sustained");
    Expect(world.GuidedShots > 0 && world.Turns > 0,"Homing in live combat");
    shields+=world.ShieldBlocks;
    blasts+=world.SplashHits;
    disabled+=world.LostGuns;
    Console.WriteLine($"N={count} guns={world.GunCount} ms={sum/ms.Length:F3} p95={ms[1709]:F3} p99={ms[1781]:F3} max={ms[^1]:F3} heap={allocated} shots={world.Fired-shots} hits={world.Hits-hits} peak={world.Peak} guided={world.GuidedShots} turns={world.Turns} blocked={world.ShieldBlocks} splash={world.SplashHits} broken={world.LostGuns}");
}
Expect(shields>0 && blasts>0 && disabled>0,"All damage paths active in stress runs");
