using System;
using System.Linq;
using Godot;
using ProjectWar.Battle;

// Run from a normal .NET process. The checks link the actual combat sources.
static void Check(bool ok, string reason)
{
    if (!ok) throw new InvalidOperationException(reason);
}

using var battle = new BattleState();
battle.Worker.Start();
int caller = System.Environment.CurrentManagedThreadId;
int thread = caller;
battle.Worker.Run(() => thread = System.Environment.CurrentManagedThreadId);
Check(thread != caller, "worker isolation");
battle.Resize(20);
var units = battle.Units;
for (int i = 0; i < units.hp.Length; ++i)
{
    units.Other[i] = UnitRow.Initial;
    units.hp[i] = 100;
}
units.hp[0] = 0;
units.is_player[1] = true;
units.owner_peer[2] = 4;
units.Other[3].parked_by = 2;
battle.ScheduleDecisions(10, true);
battle.Worker.Join();
Check(battle.Ready == 0, "AI must skip dead, human, remote and empty hulls");
battle.ScheduleDecisions(10, true);
battle.Worker.Join();
Check(battle.Ready == 4 && battle.Decisions[0] == 4, "decision rotation");

const double dt = 1.0 / 60;
var actions = battle.Actions;
actions.Begin(20, dt);
for (int i = 0; i < 20; i++) actions.Bind(i, units, i, 0.2, 1, 0, true);
battle.Worker.Run(actions.Compute);
Check(actions.Rows[0].Clock.Kind == UnitActionBatch.TransitionKind.Loss, "destruction");
Check(actions.Rows[1].Clock.Now.Time == dt, "action clock");
var bank = battle.Weapons;
int[] slots = [-1];
bank.Put(slots, 0, new(new(0, dt, 1, true), new(3, 5, 6, false), true, 60));
battle.Worker.Run(() => bank.Prepare(dt));
var shot = bank.Consume(slots[0], dt);
Check(shot.Feed.Rounds == 6 && shot.Feed.Reserve == 2 && !shot.Time.Locked, "reload and cooldown");
bank.End();

var motion = new MotorFrame(new ContactField());
motion.Begin(1, dt, (float)dt);
motion.Rows[0] = new()
{
    Table = new(Enumerable.Repeat(100f, 12).ToArray(), [3, 3], false, true, false, 50,
        10, 200, false, false, false, -1, 50, 10, 10, 10),
    Aim = Vector2.Right, Move = Vector2.Right, Terrain = 1, SpeedFactor = 1
};
battle.Worker.Run(motion.Integrate);
Check(motion.Rows[0].End.X > 0 && motion.Rows[0].End.Y == 0, "movement");

var points = battle.Objectives;
points.Reserve(2, 1);
points.Points[0] = new() { Center = new(0, 0), Radius2 = 9, Owner = -1, Capturing = 1 };
points.Actors[0] = new(new(1, 0), 1, true);
points.Actors[1] = new(new(2, 0), 1, true);
points.Interval = 8;
battle.Worker.Run(points.Step);
Check(points.Points[0].Taken && points.Participants(0).Length == 2, "shared capture credit");
var supply = battle.Supply;
supply.Begin(1, 1, 0.25);
supply.Zones[0] = new(1, default, 50);
supply.Input[0] = new(1, default, 1.875, true);
battle.Worker.Run(supply.Step);
Check(supply.Output[0].Active == 0.125, "partial supply pulse");
Check(MatchRules.Settle(5000, 5000, 1000, 1600, 300, 600).Total == 4400, "late join");
bool caught = false;
try { battle.Worker.Run(() => throw new ArithmeticException()); }
catch (ArithmeticException) { caught = true; }
Check(caught, "worker exceptions propagate to submitter");
for (int n = 0; n < 1024; n++) battle.Worker.Run(supply.Step);
Check(battle.Worker.Batches >= 1033, "worker recovery");
Console.WriteLine($"PASS managed simulation without engine, {battle.Worker.Batches} batches");
