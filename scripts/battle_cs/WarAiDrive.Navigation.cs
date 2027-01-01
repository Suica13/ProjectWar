using System;
using Godot;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarMotorKernel
{
    internal double DragTime => (_inertia >= 0 ? _inertia : 0.32) * (_aircraft ? 3.75 : _ship ? 2.2 : 2);
    internal double CruiseSpeed => _speeds[0];
    internal double ThrustSpeed => _speeds[6];
}

public partial class WarUnitState
{
    internal readonly Waypoints Route = new();
    public Vector2[] route_points { get => Route.Snapshot; set => Route.Replace(value); }
    public void clear_route() => Route.Replace([]);
}

public partial class WarAiDrive
{
    private static readonly StringName Pilot = "state_kernel", Line = "line_clear", City = "city",
        Terrain = "grid", PathBudget = "path_budget", PathCount = "paths_computed", RouteQuery = "route";

    public double space_drag(Node2D actor) => actor.Get(Pilot).As<WarUnitState>().Motor.DragTime;

    public Vector2 follow(Node world, Node2D actor, GDictionary state, Vector2 destination) =>
        Follow(world, actor.Get(Pilot).As<WarUnitState>(), state, destination);

    // Only the map adapter can answer ray and route requests. Consume paths
    // by moving a cursor, never by shifting the rest of a Godot packed array.
    private static Vector2 Follow(Node world, WarUnitState unit, GDictionary memory, Vector2 destination)
    {
        var route = unit.Route;
        var pos = unit.Body.Position;
        if (unit.in_space && world.Call(Line, pos, destination).AsBool())
        {
            unit.clear_route();
            return Coast(unit, memory, destination);
        }
        double now = world.Get("elapsed").AsDouble();
        var previous = now - Time(memory, BattleKey.NavTime, double.NegativeInfinity) <= 0.6 &&
            memory.TryGetValue(BattleKey.NavSample, out var sample) ? sample.AsVector2() : pos;
        memory[BattleKey.NavSample] = pos;
        memory[BattleKey.NavTime] = now;
        if (unit.path_refresh <= 0)
        {
            var city = world.Get(City).AsGodotObject();
            bool jumping = city.Get(Terrain).As<AStarGrid2D>().JumpingEnabled;
            var goal = memory.TryGetValue(BattleKey.NavGoal, out var g) ? g.AsVector2() : Vector2.Inf;
            var last = memory.TryGetValue(BattleKey.NavPosition, out var p) ? p.AsVector2() : Vector2.Inf;
            bool needed = route.NeedsRoute(pos, destination, goal, last, jumping);
            int budget = world.Get(PathBudget).AsInt32();
            if (needed && budget > 0)
            {
                route.Replace(city.Call(RouteQuery, pos, destination).AsVector2Array());
                previous = pos;
                memory[BattleKey.NavGoal] = destination;
                world.Set(PathBudget, budget - 1);
                world.Set(PathCount, world.Get(PathCount).AsInt32() + 1);
            }
            if (!needed || budget > 0)
            {
                memory[BattleKey.NavPosition] = pos;
                unit.path_refresh = 1 + unit.actor_id % 7 * 0.1;
            }
        }
        route.Retire(previous, pos);
        if (unit.in_space && route.Count > 0)
        {
            int i = Math.Min(route.Count - 1, 6);
            while (i > 0 && !world.Call(Line, pos, route[i]).AsBool()) --i;
            return Coast(unit, memory, route[i]);
        }
        var motor = unit.Motor;
        var move = route.Ground(pos, unit.Body.Velocity, motor.ThrustSpeed, motor.Hover, motor.Vehicle, out bool brake);
        if (brake) memory[Braking] = true;
        return move;
    }

    private static Vector2 Coast(WarUnitState unit, GDictionary memory, Vector2 goal)
    {
        var motor = unit.Motor;
        var move = Waypoints.Coast(goal - unit.Body.Position, unit.Body.Velocity, motor.DragTime,
            motor.ThrustSpeed * 1.25 * motor.terrain_mobility(), motor.CruiseSpeed, out bool brake);
        memory[Braking] = brake;
        return move;
    }

    public Vector2 approach(Node world, WarUnitState unit, GDictionary memory, Vector2 destination, bool flat, float radius)
    {
        var pos = unit.Body.Position;
        var offset = destination - pos;
        float distance2 = offset.LengthSquared();
        if (distance2 > 230 * 230)
        {
            if (!unit.in_space && flat && distance2 < 1800 * 1800)
            {
                var side = offset.Normalized().Orthogonal() * radius;
                if (world.Call(Line, pos, destination).AsBool() &&
                    world.Call(Line, pos + side, destination + side).AsBool() &&
                    world.Call(Line, pos - side, destination - side).AsBool())
                {
                    unit.clear_route();
                    memory[Braking] = offset.Length() < 230 + unit.Body.Velocity.Length() * 0.5;
                    return offset.Normalized();
                }
            }
            return Follow(world, unit, memory, destination);
        }
        if (!world.Call(Line, pos, destination).AsBool()) return Follow(world, unit, memory, destination);
        memory[Braking] = true;
        unit.clear_route();
        var motor = unit.Motor;
        return Waypoints.Dock(offset, unit.Body.Velocity, unit.in_space ? motor.DragTime : motor.Hover ? 0.64 : 0.32,
            motor.Vehicle, motor.CruiseSpeed);
    }
}
