using System;
using Godot;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;
using Task = ProjectWar.Battle.CommandBook.Task;

namespace ProjectWar.Battle;

// The network schema is kept at the port. No live Godot dictionary is
// retained by the command book or aliased to a handover packet.
public partial class WarAiOrders : RefCounted
{
    private readonly CommandBook _book = new();
    private static readonly string[] Labels = ["move", "hold", "patrol", "attack"];
    private static readonly StringName Actors = "actors", State = "state_kernel";
    private readonly GDictionary _empty = new();
    private static double Number(GDictionary d, string key, double fallback = 0) =>
        d.TryGetValue(key, out var v) ? v.AsDouble() : fallback;

    private bool Bind(int id, string source, GDictionary d, double now, bool restoring)
    {
        if (!d.TryGetValue(BattleKey.Kind, out var type)) return false;
        int kind = Array.IndexOf(Labels, type.AsString());
        if (kind < 0) return false;
        Vector2 pos = default;
        if (d.TryGetValue(BattleKey.Position, out var origin))
        {
            if (origin.VariantType != Variant.Type.Vector2) return false;
            pos = origin.AsVector2();
        }
        Vector2[] points = [];
        if (d.TryGetValue(BattleKey.Waypoints, out var raw))
        {
            if (raw.VariantType != Variant.Type.Array) return false;
            using var list = raw.AsGodotArray();
            if (list.Count > 32) return false;
            points = new Vector2[list.Count];
            for (int i = 0; i < points.Length; ++i)
            {
                using var item = list[i];
                if (item.VariantType != Variant.Type.Vector2 || !(points[i] = item.AsVector2()).IsFinite()) return false;
            }
        }
        double ttl = Number(d, "ttl");
        if (!double.IsFinite(ttl)) return false;
        double expiry = restoring ? Number(d, "expires", -1) : ttl > 0 ? now + ttl : -1;
        return _book.Put(id, new(source, (Task)kind, pos, points, (int)Number(d, "target", -1),
            Number(d, "radius", 350), (int)Number(d, "priority"), expiry, (long)Number(d, "serial")), now, restoring);
    }

    private static GDictionary Write(CommandBook.Order order)
    {
        using var points = new GArray();
        foreach (var point in order.Waypoints) points.Add(point);
        return new()
        {
            [BattleKey.Kind] = Labels[(int)order.Kind], [BattleKey.Position] = order.Position, [BattleKey.Waypoints] = points,
            [BattleKey.Target] = order.Target, [BattleKey.Radius] = order.Radius, [BattleKey.Priority] = order.Priority,
            [BattleKey.Expires] = order.Expires, [BattleKey.Serial] = order.Serial
        };
    }

    public bool issue(int actor, string source, GDictionary value, double now) => Bind(actor, source, value, now, false);
    public void clear(int actor, string source = "") => _book.Clear(actor, source);
    public GDictionary active(int actor, double now) => _book.Active(actor, now) is { } order ? Write(order) : _empty;

    public GDictionary objective(Node2D body, GDictionary memory, GDictionary fallback, double now)
    {
        var unit = body.Get(State).As<WarUnitState>();
        var order = _book.Active(unit.actor_id, now);
        if (order == null) { memory[BattleKey.Order] = _empty; return fallback; }
        Vector2 destination = order.Position;
        if (order.Kind == Task.Attack)
        {
            using var roster = body.GetParent().Get(Actors).AsGodotArray();
            int id = order.Target;
            var target = (uint)id < roster.Count ? roster[id].As<Node2D>().Get(State).As<WarUnitState>() : null;
            if (target == null || target.team == unit.team || target.hp <= 0 || target.awaiting_deployment)
            { memory[BattleKey.Order] = _empty; return fallback; }
            destination = target.Body.Position;
        }
        else if (order.Kind == Task.Patrol)
        {
            int leg = order.Waypoint(body.Position, (long)Number(memory, "order_serial", -1), (int)Number(memory, "patrol_leg"));
            memory[BattleKey.PatrolLeg] = leg;
            destination = order.Waypoints[leg];
        }
        // Reuse a projection until a different producer wins or is replaced.
        if (!memory.TryGetValue(BattleKey.Order, out var old) || old.VariantType != Variant.Type.Dictionary ||
            !Matches(old, order.Serial)) memory[BattleKey.Order] = Write(order);
        memory[BattleKey.OrderSerial] = order.Serial;
        return new() { [BattleKey.Position] = destination, [BattleKey.Hq] = false, [BattleKey.Ordered] = true };
    }

    private static bool Matches(Variant old, long serial)
    {
        using var data = old.AsGodotDictionary();
        return data.TryGetValue(BattleKey.Serial, out var value) && value.AsInt64() == serial;
    }

    public GDictionary snapshot()
    {
        using var entries = new GDictionary();
        foreach (var pair in _book.Entries)
        {
            using var bucket = new GDictionary();
            foreach (var item in pair.Value)
            {
                using var order = Write(item);
                bucket[item.Source] = order;
            }
            entries[pair.Key] = bucket;
        }
        return new() { [BattleKey.Entries] = entries, [BattleKey.Serial] = _book.Serial };
    }

    public void restore(GDictionary source)
    {
        _book.Entries.Clear();
        _book.Serial = (long)Number(source, "serial");
        if (!source.TryGetValue(BattleKey.Entries, out var raw)) return;
        using var entries = raw.AsGodotDictionary();
        foreach (var entry in entries)
        {
            using var bucket = entry.Value.AsGodotDictionary();
            foreach (var pair in bucket)
            {
                using var order = pair.Value.AsGodotDictionary();
                Bind(entry.Key.AsInt32(), pair.Key.AsString(), order, 0, true);
            }
        }
    }
}
