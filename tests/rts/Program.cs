using System;
using System.Diagnostics;
using System.IO;
using System.Numerics;
using ProjectWar.Fleet;

static void Expect(bool ok, string msg)
{
    if (!ok) throw new InvalidOperationException(msg);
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
Console.WriteLine("PASS carrier orders, movement, target, hangar, victory");
for (int t=0;t<900;t++) normal.Step();
Expect(normal.Hits>0 && normal.Lost>0, "Live combat");
int survivors=0;
for (int i=0;i<8;i++) survivors+=normal.Alive(i);
Expect(survivors+normal.Lost==280, "Death accounting");
Console.WriteLine($"PASS 15s live battle | shots {normal.Fired} hits {normal.Hits} lost {normal.Lost}");
foreach (int count in new[]{100,280,300,500})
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
    Console.WriteLine($"N={count} guns={world.GunCount} ms={sum/ms.Length:F3} p95={ms[1709]:F3} p99={ms[1781]:F3} max={ms[^1]:F3} heap={allocated} shots={world.Fired-shots} hits={world.Hits-hits} peak={world.Peak}");
}
