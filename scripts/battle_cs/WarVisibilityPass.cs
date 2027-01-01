using Godot;
using System;
using System.Collections.Generic;
using GArray = Godot.Collections.Array;

namespace ProjectWar.Battle;

/// <summary>
/// Local fog for all maps. Snapshot one team once per physics step, then test
/// direct sight and shared contacts in roster order. No networking side effects.
/// </summary>
public partial class WarVisibilityPass : RefCounted
{
    // Input bits from fog_of_war.gd. Bits 6 and 7 are the actor's retry phase.
    private const byte Friendly = 1, Linked = 2, Relay = 4, Tracked = 8;
    private const byte OnScreen = 16, Seen = 32;
    private sealed class Contact(Node2D actor)
    {
        internal readonly Node2D Actor = actor;
        internal Vector2 Position;
        internal Rect2 Area;
        internal double Retry;
        internal int Source = -1;
    }
    private Contact[] _contacts = [];
    private int[] _relays = [];
    private readonly PhysicsRayQueryParameters2D _ray = new() { CollisionMask = 1 };

    public void bind_roster(GArray actors)
    {
        // Pilot switches can insert, replace and remove actors mid-match.
        // A relay belongs to the actor, never to a reused roster slot.
        var previous = new Dictionary<Node2D, Contact>();
        foreach (var c in _contacts) previous[c.Actor] = c;
        var slots = new Dictionary<Node2D, int>();
        var next = new Contact[actors.Count];
        for (int i = 0; i < next.Length; i++)
        {
            using var actor = actors[i];
            var unit = (Node2D)actor.AsGodotObject();
            next[i] = previous.TryGetValue(unit, out var contact) ? contact : new Contact(unit);
            slots[unit] = i;
        }
        foreach (var c in next)
            if (c.Source >= 0) c.Source = slots.GetValueOrDefault(_contacts[c.Source].Actor, -1);
        _contacts = next;
        _relays = new int[next.Length];
    }

    private static readonly StringName Sight = "sight";

    private bool Clear(PhysicsDirectSpaceState2D space, WarProjectileQuery? terrain,
        GodotObject? relief, Node2D viewer, Vector2 a, Contact target)
    {
        if (relief != null && !relief.Call(Sight, viewer, target.Actor).AsBool()) return false;
        var b = target.Position;
        if (terrain != null && terrain.clear_corridor(a, b)) return true;
        _ray.From = a;
        _ray.To = b;
        using var hit = space.IntersectRay(_ray);
        return hit.Count == 0;
    }

    private static bool Covers(Vector2 a, Vector2 b, double reach)
    {
        if (reach > 1380.0) return a.DistanceSquaredTo(b) <= reach * reach;
        var d = (a - b).Abs();
        return d.X <= 1200 && d.Y <= 675;
    }

    public byte[] evaluate(PhysicsDirectSpaceState2D space, WarProjectileQuery? terrain, Node2D observer, GodotObject? relief,
        double range, Rect2 view, byte[] state, double[] radii, double time, bool reset)
    {
        Vector2 eye = observer.Position;
        int count = 0;
        Rect2 coverage = default;
        for (int i = 0; i < _contacts.Length; i++)
        {
            var c = _contacts[i];
            if (reset)
            {
                c.Source = -1;
                c.Retry = 0;
            }
            if ((state[i] & (Tracked | Relay)) != 0) c.Position = c.Actor.Position;
            if ((state[i] & Relay) == 0) continue;
            // Match the original relay union. A target outside it must not
            // consume its next retry opportunity.
            var half = radii[i] > 1380 ? Vector2.One * (float)radii[i] : new Vector2(1200, 675);
            c.Area = new Rect2(c.Position - half, half * 2).Grow(1);
            coverage = count == 0 ? c.Area : coverage.Merge(c.Area);
            _relays[count++] = i;
        }
        for (int i = 0; i < _contacts.Length; i++)
        {
            byte flags = state[i];
            if ((flags & Tracked) == 0) continue;
            var c = _contacts[i];
            var p = c.Position;
            bool direct = view.HasPoint(p);
            if (direct) state[i] |= OnScreen;
            if ((flags & Linked) != 0 || ((direct || Covers(eye, p, range)) && Clear(space, terrain, relief, observer, eye, c)))
            {
                state[i] |= Seen;
                continue;
            }
            if ((flags & Friendly) != 0 || count == 0 || !coverage.HasPoint(p)) continue;

            int last = c.Source;
            if (last >= 0 && (state[last] & Relay) != 0 &&
                Covers(_contacts[last].Position, p, radii[last]) && Clear(space, terrain, relief, _contacts[last].Actor, _contacts[last].Position, c))
            {
                state[i] |= Seen;
                continue;
            }
            if (time < c.Retry) continue;
            for (int r = 0; r < count; r++)
            {
                int j = _relays[r];
                var a = _contacts[j].Position;
                if (j == last || !_contacts[j].Area.HasPoint(p) || !Covers(a, p, radii[j]) || !Clear(space, terrain, relief, _contacts[j].Actor, a, c)) continue;
                c.Source = j;
                c.Retry = 0;
                state[i] |= Seen;
                break;
            }
            if ((state[i] & Seen) == 0)
            {
                c.Source = -1;
                c.Retry = time + (4 + (flags >> 6)) / 60.0;
            }
        }
        return state;
    }
}
