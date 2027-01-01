using System;
using System.Buffers;
using Godot;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarBattleGrid
{
    public long decisions_issued { get; internal set; }
}

// Scene reads (path queries, relief, custom shapes and station claims) are ordered.
// Only the immutable Engagement records enter the simulation worker. Pooled rows
// carry the decisions back to the same seat, even for one-off editor queries.
public partial class WarAiDrive
{
    private static class AiScene
    {
        internal static readonly StringName Memory = "_state", InDanger = "_in_danger", CanReturn = "can_emergency_return", Cargo = "cargo",
            Cancel = "cancel_emergency_return", Goal = "attack_objective", Rally = "_station",
            Points = "control_points", Objective = "objective", Repair = "repair_base",
            Radius = "base_radius", Retreat = "retreat_until",
            Capture = "_capture", Resolve = "_resolve_structure", Submit = "submit_ai_command",
            CanTackle = "_can_tackle", Kernel = "state_kernel", Spawn = "spawn_index",
            Updates = "ai_updates", Relief = "relief", Arsenal = "arsenal", Sensor = "sensor_reach",
            Operation = "operation", Actors = "actors";
    }

    private readonly record struct Request(WarUnitState Unit, Node2D? Target, GDictionary State,
        GDictionary Objective, GDictionary Blocker, Vector2 Destination, int Style, bool Withdraw,
        bool Capturing, bool Repairing, bool Relief);

    private readonly GDictionary _unassigned = new();
    public void exposed(WarUnitState unit, GDictionary state, double now)
    {
        state[BattleKey.LastExposure] = unit.Body.Position;
        state[BattleKey.RetryReturn] = now + 4;
    }

    public void interrupt_supply(WarUnitState unit, GDictionary state, WarUnitState attacker, double now)
    {
        bool responding = now < Time(state, BattleKey.DefendUntil);
        state[BattleKey.DefendUntil] = now + 4;
        state[BattleKey.NextDecision] = 0.0;
        if (attacker.hp <= 0 || attacker.awaiting_deployment) return;
        state[BattleKey.Target] = attacker.Body;
        state[BattleKey.Rethink] = now + 1;
        if (!responding) state[BattleKey.FireAfter] = now + 0.18;
    }

    public bool recall(Node world, Node scene, WarUnitState unit, GDictionary memory,
        GDictionary hq, Variant target, double now)
    {
        if (world.Get(AiScene.Operation).VariantType != Variant.Type.Nil ||
            unit.Body.Get(AiScene.Cargo).VariantType != Variant.Type.Nil ||
            !unit.Body.Call(AiScene.CanReturn).AsBool()) return false;
        var center = new Vector2(hq[BattleKey.X].AsSingle(), hq[BattleKey.Y].AsSingle());
        double left = unit.Body.Position.DistanceTo(center) - world.Call(AiScene.Radius, hq).AsDouble();
        var motor = unit.Motor;
        double speed = Math.Max(motor.CruiseSpeed, (motor.CruiseSpeed + motor.ThrustSpeed) * 0.5);
        if (unit.in_space) speed *= 1.25;
        if (left < Math.Max(2000, speed * 13)) return false;
        if (scene.Call(AiScene.InDanger, unit.Body, target).AsBool())
        {
            exposed(unit, memory, now);
            return false;
        }
        if (now < Time(memory, BattleKey.RetryReturn) || memory.TryGetValue(BattleKey.LastExposure, out var pos)
            && unit.Body.Position.DistanceSquaredTo(pos.AsVector2()) < 300 * 300) return false;
        memory[BattleKey.NextSafetyCheck] = now + 0.2;
        memory[BattleKey.RetryReturn] = now + 5;
        memory[Boost] = false;
        memory.Remove(Direction);
        unit.clear_route();
        unit.path_refresh = 0;
        using var order = new GDictionary { [BattleKey.ReturnDestination] = hq[BattleKey.Id].AsString() };
        world.Call(AiScene.Submit, unit.actor_id, order);
        return true;
    }

    public void decide(Node world, Node scene, WarBattleGrid grid, WarAiDirector director, WarAiOrders orders,
        GDictionary pressure, WarThreatField? threats, GodotObject? sector, double now, double spacing,
        int[] indices, int count, WarUnitState? single)
    {
        if (count == 0) return;
        var rows = ArrayPool<Request>.Shared.Rent(count);
        int ready = 0, updates = 0;
        bool scripted = single == null && world.Get(AiScene.Operation).VariantType != Variant.Type.Nil;
        using var actors = world.Get(AiScene.Actors);
        using var points = sector != null ? world.Get(AiScene.Points) : default;
        bool retreatPhase = sector != null && sector.Get(AiScene.Retreat).AsDouble() > 0;
        try
        {
            for (int j = 0; j < count; ++j)
            {
                var unit = single ?? grid.Seats[indices[j]];
                if (single == null && (unit.awaiting_deployment || (scripted && unit.team == 0))) continue;
                ++updates;
                var body = unit.Body;
                var state = scene.Call(AiScene.Memory, body).AsGodotDictionary();
                if (unit.emergency_return_remaining >= 0)
                {
                    if (now < Time(state, BattleKey.NextSafetyCheck)) continue;
                    state[BattleKey.NextSafetyCheck] = now + 0.2;
                    if (!scene.Call(AiScene.InDanger, body, state[BattleKey.Target]).AsBool()) continue;
                    body.Call(AiScene.Cancel);
                    exposed(unit, state, now);
                    state[BattleKey.NextDecision] = 0.0;
                }
                int style = decision_due(unit, state, now);
                if (style < 0) continue;
                ++grid.decisions_issued;
                var terrain = body.Get(AiScene.Relief).AsGodotObject();
                GDictionary objective;
                if (sector != null)
                {
                    objective = sector.Call(AiScene.Objective, points, body).AsGodotDictionary();
                    if (retreatPhase)
                    {
                        var rally = objective.TryGetValue(BattleKey.Point, out var site) ?
                            scene.Call(AiScene.Rally, body, state, site, false).AsVector2() : objective[BattleKey.Position].AsVector2();
                        var direction = approach(world, unit, state, rally, terrain == null, 30);
                        using var fallback = new GDictionary { [BattleKey.Move] = direction, [BattleKey.Aim] = direction,
                            [BattleKey.Target] = rally, [BattleKey.Boost] = direction.LengthSquared() > 0.25 && !unit.boost_exhausted,
                            [BattleKey.Fire] = false, [BattleKey.Secondary] = false };
                        world.Call(AiScene.Submit, unit.actor_id, fallback);
                        continue;
                    }
                }
                else
                {
                    objective = orders.objective(body, state, _unassigned, now);
                    if (objective.Count == 0) objective = scene.Call(AiScene.Goal, body).AsGodotDictionary();
                }
                double sensor = body.Get(AiScene.Arsenal).AsGodotObject().Get(AiScene.Sensor).AsDouble();
                var target = director.acquire(unit, state, now, style, grid, pressure, sensor, terrain, actors);
                var destination = objective[BattleKey.Position].AsVector2();
                bool withdraw = retreat(unit, style, state.TryGetValue(BattleKey.Retreat, out var last) && last.AsBool(),
                    unit.Weapons.prepare_supply());
                state[BattleKey.Retreat] = withdraw;
                if (now < Time(state, BattleKey.DefendUntil)) withdraw = false;
                using var hq = withdraw ? world.Call(AiScene.Repair, body).AsGodotDictionary() : null;
                withdraw = hq != null && hq.Count != 0;
                bool capturing = !withdraw && target == null && objective.ContainsKey(BattleKey.Point);
                bool repairing = false;
                if (withdraw)
                {
                    if (recall(world, scene, unit, state, hq!, target == null ? default(Variant) : target, now)) continue;
                    var center = new Vector2(hq![BattleKey.X].AsSingle(), hq[BattleKey.Y].AsSingle());
                    repairing = body.Position.DistanceTo(center) < world.Call(AiScene.Radius, hq).AsDouble() - 30;
                    destination = repairing ? center : scene.Call(AiScene.Rally, body, state, hq, true).AsVector2();
                }
                else if (capturing)
                    destination = scene.Call(AiScene.Rally, body, state, objective[BattleKey.Point], false).AsVector2();
                else if (sector == null && state.Remove(BattleKey.StationId)) grid.release_station(unit.actor_id);
                state[Braking] = false;
                var hit = target == null ? _unassigned :
                    scene.Call(AiScene.Capture, body, state, target, destination, withdraw, style).AsGodotDictionary();
                rows[ready++] = new(unit, target, state, objective, hit, destination, style, withdraw,
                    capturing, repairing, terrain != null);
            }
            world.Set(AiScene.Updates, world.Get(AiScene.Updates).AsInt64() + updates);
            grid.resolve_plans();
            for (int i = 0; i < ready; ++i)
                Commit(world, scene, grid, threats, sector != null, now, spacing, in rows[i]);
        }
        finally { ArrayPool<Request>.Shared.Return(rows, clearArray: true); }
    }

    private void Commit(Node world, Node scene, WarBattleGrid grid, WarThreatField? threats, bool front,
        double now, double spacing, in Request row)
    {
        var unit = row.Unit;
        var body = unit.Body;
        var target = row.Target;
        var memory = row.State;
        var goal = row.Objective;
        var destination = row.Destination;
        // Only a map structure or an editor query needs a mutable plan
        // dictionary. Keep ordinary combat in the worker's typed result.
        bool structure = false;
        double distance;
        Engagement.Order plan;
        using var site = target == null || unit.Weapons.NeedsBreach
            ? unit.Weapons.route_plan(scene, memory, target, destination, row.Blocker) : null;
        if (site == null) plan = unit.Weapons.ConsumePlan(memory, out distance);
        else plan = ReadSite(site, out distance, out structure);
        var aim = plan.Aim;
        var move = plan.Move;
        bool clear = plan.Clear;
        destination = plan.Destination;
        if (!clear || row.Withdraw || target == null)
        {
            move = row.Repairing ? default : row.Capturing || row.Withdraw
                ? approach(world, unit, memory, destination, !row.Relief, 30)
                : Follow(world, unit, memory, destination);
            if (target == null)
                aim = !unit.in_space ? move : body.Position.DistanceTo(destination) > 60
                    ? body.Position.DirectionTo(destination) : Vector2.FromAngle((float)unit.facing);
        }
        if (target == null && !row.Withdraw && site != null)
        {
            scene.Call(AiScene.Resolve, body, memory, site, destination, goal[BattleKey.Hq], _unassigned, move);
            if (site[BattleKey.Clear].AsBool())
            {
                plan = ReadSite(site, out distance, out structure);
                clear = true;
                move = plan.Move;
                aim = plan.Aim;
            }
        }
        if (structure)
        {
            target = null;
            destination = plan.Target;
        }
        var position = goal[BattleKey.Position].AsVector2();
        if (front && clear && !row.Withdraw && target != null && body.Get(AiScene.Spawn).AsInt32() % 3 != 2 &&
            !plan.Scoped && plan.Artillery < 0)
        {
            using var point = goal[BattleKey.Point].AsGodotDictionary();
            if (body.Position.DistanceTo(position) > point[BattleKey.Radius].AsDouble() * 0.87)
            {
                var station = scene.Call(AiScene.Rally, body, memory, point, false).AsVector2();
                move = approach(world, unit, memory, station, !row.Relief, 30);
            }
        }
        if (!row.Withdraw && memory.TryGetValue(BattleKey.Order, out var raw))
        {
            using var order = raw.AsGodotDictionary();
            if (order.TryGetValue(BattleKey.Kind, out var kind))
            {
                var mode = kind.AsString();
                if (mode == "move" || mode == "patrol" || (mode == "hold" &&
                    body.Position.DistanceSquaredTo(position) > Math.Pow(order[BattleKey.Radius].AsDouble(), 2)))
                    move = Follow(world, unit, memory, position);
                else if (mode == "hold" && target == null) move = default;
            }
        }
        plan.Move = move;
        plan.Aim = aim;
        bool contact = target != null && clear && !row.Withdraw && distance <= 90 &&
            scene.Call(AiScene.CanTackle, body, target).AsBool();
        using var action = Command(unit, target?.Get(AiScene.Kernel).As<WarUnitState>(), memory, grid,
            threats, plan, distance, destination, row.Withdraw, row.Capturing, row.Repairing, now, row.Style,
            spacing, contact, row.Relief);
        if (action[BattleKey.Fire].AsBool() || action[BattleKey.Secondary].AsBool() || action[BattleKey.Tackle].AsBool() ||
            action.ContainsKey(BattleKey.ArtillerySlot)) exposed(unit, memory, now);
        world.Call(AiScene.Submit, unit.actor_id, action);
    }

    private static Engagement.Order ReadSite(GDictionary site, out double distance, out bool structure)
    {
        distance = site[BattleKey.Distance].AsDouble();
        structure = site.TryGetValue(BattleKey.Structure, out var value) && value.AsBool();
        return new(site[BattleKey.Aim].AsVector2(), site[BattleKey.Move].AsVector2(), site[BattleKey.Destination].AsVector2(),
            site[BattleKey.Target].AsVector2(), site[BattleKey.Slot].AsInt32(), site[BattleKey.ArtillerySlot].AsInt32(),
            site[BattleKey.Clear].AsBool(), site[BattleKey.Scoped].AsBool(), site[BattleKey.Fire].AsBool(),
            site[BattleKey.Secondary].AsBool(), site[BattleKey.Guard].AsBool(), site[BattleKey.Perceived].AsBool(),
            false, false, 0);
    }
}
