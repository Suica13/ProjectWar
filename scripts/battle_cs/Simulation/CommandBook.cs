using System;
using System.Collections.Generic;
using Godot;

namespace ProjectWar.Battle;

// A held objective is independent of whether the current decision can fire.
// Command source + serial is also the identity restored after host migration.
internal sealed class CommandBook
{
    internal enum Task { Move, Hold, Patrol, Attack }
    internal sealed record Order(string Source, Task Kind, Vector2 Position, Vector2[] Waypoints,
        int Target, double Radius, int Priority, double Expires, long Serial)
    {
        internal int Waypoint(Vector2 origin, long previous, int leg)
        {
            leg = previous == Serial && leg >= 0 ? leg % Waypoints.Length : 0;
            return origin.DistanceSquaredTo(Waypoints[leg]) < 80 * 80 ? (leg + 1) % Waypoints.Length : leg;
        }
    }

    internal readonly Dictionary<int, List<Order>> Entries = new();
    internal long Serial;

    internal Order? Active(int id, double time)
    {
        if (!Entries.TryGetValue(id, out var orders)) return null;
        Order? selected = null;
        for (int i = orders.Count - 1; i >= 0; --i)
        {
            var item = orders[i];
            if (item.Expires >= 0 && time >= item.Expires) { orders.RemoveAt(i); continue; }
            if (selected == null || item.Priority > selected.Priority ||
                item.Priority == selected.Priority && item.Serial > selected.Serial) selected = item;
        }
        if (orders.Count == 0) Entries.Remove(id);
        return selected;
    }

    internal bool Put(int actor, Order order, double now, bool restore)
    {
        if (actor < 0 || order.Source.Length is 0 or > 64 || !order.Position.IsFinite() ||
            !double.IsFinite(order.Expires) || !double.IsFinite(order.Radius) ||
            order.Waypoints.Length > 32 || order.Kind == Task.Patrol && order.Waypoints.Length == 0)
            return false;
        if (!restore) Active(actor, now);
        if (!Entries.TryGetValue(actor, out var bucket)) Entries[actor] = bucket = new(4);
        int at = bucket.FindIndex(o => o.Source == order.Source);
        if (at < 0 && bucket.Count >= 4) return false;
        order = order with
        {
            Priority = Math.Clamp(order.Priority, -100, 100), Radius = Math.Clamp(order.Radius, 80, 5000),
            Serial = restore ? order.Serial : ++Serial
        };
        if (at >= 0) bucket[at] = order;
        else bucket.Add(order);
        return true;
    }

    internal void Clear(int actor, string source)
    {
        if (!Entries.TryGetValue(actor, out var bucket)) return;
        if (source.Length != 0) bucket.RemoveAll(o => o.Source == source);
        if (source.Length == 0 || bucket.Count == 0) Entries.Remove(actor);
    }
}
