using Godot;
using System;
using GDictionary = Godot.Collections.Dictionary;
using Point = ProjectWar.Battle.WarFrontRules.Point;
using Transition = ProjectWar.Battle.ObjectivePass.Transition;

namespace ProjectWar.Battle;

// Scene boundary for deployment, enemy-sector AI and front-line replication.
public partial class WarFront : RefCounted
{
    private readonly WarFrontRules _front = new();
    public int attacker { get => _front.Side; set => _front.Side = value; }
    public int stage { get => _front.Stage; set => _front.Stage = value; }
    public double retreat_until { get => _front.Until; set => _front.Until = value; }
    public bool won { get => _front.Won; set => _front.Won = value; }
    public double width { get => _front.Width; set => _front.Width = value; }

    public void configure(int side, double size, double[] lines, int[] limits, int reinforcements, double seconds)
    {
        attacker = side;
        width = size;
        _front.Reinforcements = reinforcements;
        _front.RetreatSeconds = seconds;
        _front.Lines = lines;
        _front.Limits = limits;
    }

    public int budget() => _front.Budget;
    public int cost_limit() => _front.Limit;
    public bool permits(int cost) => _front.Permits(cost);
    public void restore(int next, double until) => _front.Restore(next, until);
    public double depth(double x) => _front.Depth(x);
    public bool behind(int team, double x) => _front.Behind(team, x);
    public int boundary(int team) => _front.Boundary(team);
    public int remaining(double now) => _front.SecondsLeft(now);
    public bool stranded(WarUnitState actor, double x) =>
        actor.hp > 0 && !actor.awaiting_deployment && actor.parked_by < 0 && _front.Behind(actor.team, x);

    private static Point Read(GDictionary p, bool position)
    {
        bool locked = !p.TryGetValue("locked", out var l) || l.AsBool();
        int owner = p.TryGetValue("owner", out var o) ? o.AsInt32() : -1;
        int sector = p.TryGetValue("sector", out var s) ? s.AsInt32() : -1;
        int enemies = !locked && p.TryGetValue(owner == 0 ? "units_b" : "units_a", out var n) ? n.AsInt32() : 0;
        return new(sector, owner, locked, enemies,
            position ? new(p["x"].AsSingle(), p["y"].AsSingle()) : default);
    }

    public bool under_attack(GDictionary point) => Read(point, false).Contested;
    public bool deployable(GDictionary point, int team) => _front.Deployable(Read(point, false), team);
    public GDictionary objective(Variant source, int team, int spawn, Vector2 current, bool transit)
    {
        using var points = source.AsGodotArray();
        int count = points.Count;
        Span<Point> input = count <= 64 ? stackalloc Point[count] : new Point[count];
        for (int i = 0; i < count; ++i)
        {
            using var entry = points[i];
            using var p = entry.AsGodotDictionary();
            input[i] = Read(p, true);
        }
        var next = _front.Objective(input, team, spawn, new(current.X, current.Y), transit);
        var result = new GDictionary { ["position"] = new Vector2(next.Position.X, next.Position.Y), ["hq"] = false };
        if (next.Point >= 0) result["point"] = points[next.Point];
        return result;
    }

    public int next(WarBattleSimulation simulation, Variant source, double tickets, double remaining)
    {
        using var points = source.AsGodotArray();
        return simulation.sector_transition(points, attacker, stage, _front.Last, remaining <= 0 || tickets <= 0, retreat_until);
    }

    public void apply(int code, double now, Variant tickets, Variant source)
    {
        using var gauge = tickets.AsGodotArray();
        using var points = source.AsGodotArray();
        var change = (Transition)code;
        _front.Apply(change, now);
        if (change == Transition.Advance)
        {
            gauge[attacker] = gauge[attacker].AsInt64() + _front.Reinforcements;
            gauge[1 - attacker] = _front.Budget;
        }
        else if (change != Transition.EndRetreat) return;
        for (int i = 0; i < points.Count; ++i)
        {
            using var entry = points[i];
            using var p = entry.AsGodotDictionary();
            if (change == Transition.Advance)
            {
                p["locked"] = true;
                p.Remove("units_a");
                p.Remove("units_b");
            }
            else if (p["sector"].AsInt32() == stage) p["locked"] = false;
        }
    }
}
