using System;
using Godot;
using GDictionary = Godot.Collections.Dictionary;
using Site = ProjectWar.Battle.ObjectiveSelection.Site;

namespace ProjectWar.Battle;

// Only this adapter interprets the live world, memory and orders. It does
// not keep target references across world teardown or actor replacement.
public partial class WarAiDirector : RefCounted
{
    private static readonly StringName IsAlive = "base_alive", StateKernel = "state_kernel";

    public GDictionary objective(WarUnitState unit, int spawn, Vector2 size, Node city, Variant entries, Variant flags)
    {
        using var bases = entries.AsGodotArray();
        using var points = flags.AsGodotArray();
        int n = bases.Count, m = points.Count;
        Span<Site> hqs = n <= 32 ? stackalloc Site[n] : new Site[n];
        Span<Site> locations = m <= 64 ? stackalloc Site[m] : new Site[m];
        int live = 0;
        for (int i = 0; i < n; ++i)
        {
            using var item = bases[i];
            using var b = item.AsGodotDictionary();
            int owner = b[BattleKey.Owner].AsInt32();
            if (owner == unit.team || !city.Call(IsAlive, item).AsBool()) continue;
            hqs[live++] = new(new(b[BattleKey.X].AsSingle(), b[BattleKey.Y].AsSingle()), owner);
        }
        for (int i = 0; i < m; ++i)
        {
            using var item = points[i];
            using var p = item.AsGodotDictionary();
            locations[i] = new(new(p[BattleKey.X].AsSingle(), p[BattleKey.Y].AsSingle()), p[BattleKey.Owner].AsInt32(),
                p.TryGetValue(BattleKey.FlankDetour, out var flank) ? flank.AsDouble() : null);
        }
        var next = ObjectiveSelection.Choose(unit.Body.Position, size * 0.5f, unit.team, spawn, hqs[..live], locations);
        var result = new GDictionary { [BattleKey.Position] = next.Position, [BattleKey.Hq] = next.Hq };
        if (next.Point >= 0)
        {
            using var point = points[next.Point];
            result[BattleKey.Point] = point;
        }
        return result;
    }

    public double radius(double reach) => ObjectiveSelection.Reach(reach);
    public bool in_range(Vector2 start, Vector2 end, double radius, double fraction) =>
        ObjectiveSelection.InRange(start, end, radius, fraction);

    private static Node2D? Target(GDictionary state) =>
        state.TryGetValue(BattleKey.Target, out var t) && t.VariantType == Variant.Type.Object ? t.As<Node2D>() : null;

    private static bool Due(GDictionary state, double now, Node2D? target)
    {
        if (!state.TryGetValue(BattleKey.Rethink, out var time) || now >= time.AsDouble()) return true;
        if (target == null) return state.TryGetValue(BattleKey.Target, out var old) && old.VariantType == Variant.Type.Object;
        if (!IsInstanceValid(target)) return true;
        var unit = target.Get(StateKernel).As<WarUnitState>();
        return unit.hp <= 0 || unit.awaiting_deployment;
    }

    public bool needs_search(GDictionary state, double now) => Due(state, now, Target(state));

    public Node2D? acquire(WarUnitState unit, GDictionary memory, double now, int style,
        WarBattleGrid grid, GDictionary pressure, double sensor, GodotObject? relief, Variant rows)
    {
        using var order = memory.TryGetValue(BattleKey.Order, out var raw) ? raw.AsGodotDictionary() : null;
        var kind = order != null && order.TryGetValue(BattleKey.Kind, out var mode) ? mode.AsString() : "";
        if (kind == "attack" && order!.TryGetValue(BattleKey.Target, out var id))
        {
            using var roster = rows.AsGodotArray();
            int other = id.AsInt32();
            if ((uint)other < roster.Count)
            {
                using var entry = roster[other];
                var commanded = entry.As<Node2D>();
                var candidate = commanded.Get(StateKernel).As<WarUnitState>();
                if (candidate.team != unit.team && candidate.hp > 0 && !candidate.awaiting_deployment)
                {
                    memory[BattleKey.Target] = commanded;
                    return commanded;
                }
            }
        }
        var target = Target(memory);
        if (Due(memory, now, target))
        {
            var replacement = grid.target_for(unit.actor_id, unit.Body.Position, unit.team,
                ObjectiveSelection.Reach(sensor), pressure, unit.Body, relief);
            var times = ObjectiveSelection.Deadlines(now, unit.actor_id, style);
            if (replacement != target) memory[BattleKey.FireAfter] = times.fire;
            memory[BattleKey.Target] = replacement == null ? default(Variant) : replacement;
            memory[BattleKey.Rethink] = times.rethink;
            target = replacement;
        }
        if (target != null && kind == "hold")
        {
            double reach = order![BattleKey.Radius].AsDouble();
            if (target.Position.DistanceSquaredTo(order[BattleKey.Position].AsVector2()) > reach * reach) return null;
        }
        return target;
    }
}
