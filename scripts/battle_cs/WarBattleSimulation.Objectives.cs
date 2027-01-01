using Godot;
using System;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;
using Point = System.Numerics.Vector2;

namespace ProjectWar.Battle;

// Godot ingress/egress for the objective pulse. The callback order is also
// the order used by match receipts, mission tracking and network events.
public partial class WarBattleSimulation
{
    private static readonly StringName StateHandle = "state_kernel", BaseAlive = "base_alive",
        BaseRadius = "base_radius", ScoreChanged = "score_changed";

    private static Vector2 Center(GDictionary site) => new(site["x"].AsSingle(), site["y"].AsSingle());

    public GDictionary nearest_base(WarUnitState unit, Node city, GArray bases)
    {
        float nearest = float.PositiveInfinity;
        int selected = -1;
        var position = unit.Body.Position;
        for (int i = 0; i < bases.Count; ++i)
        {
            using var item = bases[i];
            using var site = item.AsGodotDictionary();
            if (site["owner"].AsInt32() != unit.team || !city.Call(BaseAlive, item).AsBool()) continue;
            float cost = position.DistanceSquaredTo(Center(site));
            if (cost < nearest) { nearest = cost; selected = i; }
        }
        return selected < 0 ? new() : bases[selected].AsGodotDictionary();
    }

    public void advance_objectives(Node world, WarBattleGrid grid, GodotObject? operation, GodotObject? front,
        GArray actors, GArray points, Node city, GArray bases, GDictionary depots, double reach,
        GDictionary idle, GodotObject ai, double delta)
    {
        operation?.Call(Step, delta);
        ResolvePoints(world, grid, actors, points, delta, front != null);
        if (front != null)
        {
            front.Call(Tick, world);
            if (world.Get(Ended).AsBool()) return;
        }
        // Include facilities that survived this very pulse. Do not marshal each
        // active zone to a temporary script dictionary and back every time.
        int count = grid.CollectDepots(depots, reach);
        var pass = grid.Simulation.Supply;
        pass.ReserveZones(count + bases.Count);
        for (int i = 0; i < bases.Count; ++i)
        {
            using var item = bases[i];
            if (!city.Call(BaseAlive, item).AsBool()) continue;
            using var hq = item.AsGodotDictionary();
            double radius = city.Call(BaseRadius, item).AsDouble();
            pass.Zones[count++] = new(hq["owner"].AsInt32(), Center(hq), radius * radius);
        }
        grid.GrantSupply(actors, count, idle, ai, world, delta);
    }

    private void ReadOccupants(WarBattleGrid grid, GArray actors)
    {
        var _objectives = grid.Simulation.Objectives;
        for (int i = 0; i < _objectives.ActorCount; ++i)
        {
            using var entry = actors[i];
            var body = entry.As<Node2D>();
            var unit = i < grid.Units.Length && body == grid.Units[i]
                ? grid.Seats[i] : body.Get(StateHandle).As<WarUnitState>();
            var position = body.Position;
            _objectives.Actors[i] = new(new Point(position.X, position.Y), unit.team,
                unit.parked_by < 0 && unit.hp > 0 && !unit.awaiting_deployment && !unit.exploded);
        }
    }

    private static ObjectivePass.Outpost ReadPoint(GDictionary point)
    {
        double r = point["radius"].AsDouble();
        return new()
        {
            Center = new(point["x"].AsSingle(), point["y"].AsSingle()),
            Radius2 = r * r,
            Progress = point.TryGetValue("progress", out var progress) ? progress.AsDouble() : 0,
            Owner = point.TryGetValue("owner", out var owner) ? owner.AsInt32() : -1,
            Capturing = point.TryGetValue("capturing", out var capturing) ? capturing.AsInt32() : -1,
            Locked = point.TryGetValue("locked", out var locked) && locked.AsBool()
        };
    }

    public GArray occupants(WarBattleGrid grid, GArray actors, GDictionary point)
    {
        var _objectives = grid.Simulation.Objectives;
        _objectives.Reserve(actors.Count, 1);
        ReadOccupants(grid, actors);
        _objectives.Points[0] = ReadPoint(point);
        _objectives.Points[0].Locked = false;
        _objectives.Interval = 0;
        _objectives.SectorRules = false;
        grid.Worker.Run(_objectives.Step);
        var members = new GArray();
        foreach (int i in _objectives.Participants(0)) members.Add(actors[i]);
        return members;
    }

    private void ResolvePoints(Node world, WarBattleGrid grid, GArray actors, GArray points,
        double delta, bool sector)
    {
        if (points.Count == 0) return;
        var _objectives = grid.Simulation.Objectives;
        _objectives.Reserve(actors.Count, points.Count);
        ReadOccupants(grid, actors);
        for (int i = 0; i < points.Count; ++i)
        {
            using var item = points[i];
            using var point = item.AsGodotDictionary();
            _objectives.Points[i] = ReadPoint(point);
        }
        _objectives.Interval = delta;
        _objectives.SectorRules = sector;
        grid.Worker.Run(_objectives.Step);
        for (int p = 0; p < _objectives.PointCount; ++p)
        {
            ref readonly var result = ref _objectives.Points[p];
            if (result.Locked) continue;
            using var item = points[p];
            using var point = item.AsGodotDictionary();
            if (sector)
            {
                point["units_a"] = result.A;
                point["units_b"] = result.B;
            }
            if (result.Lost)
            {
                point["last_owner"] = point["owner"];
                point["lost_at"] = elapsed;
            }
            point["progress"] = result.Progress;
            point["owner"] = result.Owner;
            point["capturing"] = result.Capturing;
            if (!result.Taken) continue;
            foreach (int i in _objectives.Participants(p))
            {
                if (_objectives.Actors[i].Team != result.Owner) continue;
                using var winner = actors[i];
                var actor = winner.AsGodotObject();
                var details = new GDictionary { ["point"] = point["id"].AsString() };
                Ledger.Award(world, Ledger.Seat(actor), "captureScore", MatchRules.Capture, details);
                Ledger.Task(world, actor, "capture", null, "");
            }
            world.EmitSignal(ScoreChanged);
        }
    }

    public int sector_transition(GArray points, int attacker, int stage, int last, bool expired,
        double retreatUntil)
    {
        bool secured = true;
        for (int i = 0; i < points.Count; ++i)
        {
            using var item = points[i];
            using var point = item.AsGodotDictionary();
            if (point["sector"].AsInt32() == stage && point["owner"].AsInt32() != attacker)
            { secured = false; break; }
        }
        return (int)ObjectivePass.Next(new(stage, last, expired, retreatUntil, elapsed), secured);
    }
}
