using Godot;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;
using static ProjectWar.Battle.StrategicRules;

namespace ProjectWar.Battle;

public partial class WarStrategicSupport : RefCounted
{
    private Income _income;
    private Interference _field;
    private Wave _wave;
    private readonly System.Collections.Generic.Dictionary<string, Purchase> _prices = new();
    public Vector2 field { get => _field.Center; set => _field.Center = value; }
    public Vector2 previous_field { get => _field.Previous; set => _field.Previous = value; }
    public double remaining { get => _field.Time; set => _field.Time = value; }
    public double previous_remaining { get => _field.PreviousTime; set => _field.PreviousTime = value; }
    public bool was_inside { get => _field.Inside; set => _field.Inside = value; }
    public int paid_second { get; set; }

    public void configure(GDictionary catalog, double regular, double bonus, double zone,
        double radius, double damage, int travel, int exposure, double period)
    {
        _income = new(regular, bonus);
        _field.SetRadius(zone);
        _wave = new(radius, damage, travel, exposure, period);
        _prices.Clear();
        foreach (var item in catalog)
        {
            using var spec = item.Value.AsGodotDictionary();
            _prices[item.Key.AsString()] = new Purchase(spec["cost"].AsInt32(), spec["cooldown"].AsDouble());
        }
    }

    public void jam(Vector2 point, bool keep, double duration, Vector2 viewer)
        => _field.Drop(point, keep, duration, viewer);
    public bool jammed(Vector2 point) => _field.Jammed(point);
    public bool crosses(Vector2 start, Vector2 end) => _field.Crosses(start, end);
    public bool advance_field(double dt, Vector2 viewer) => _field.Advance(dt, viewer);

    public double income(bool advancing, double gauge, double enemy) => _income.Rate(advancing, gauge, enemy);
    public void pay(double now, bool advancing, GArray gauge, GArray points)
    {
        int next = Income.Second(now);
        if (next <= paid_second) return;
        for (int team = 0; team < 2; ++team)
        {
            double rate = _income.Rate(advancing, gauge[team].AsDouble(), gauge[1 - team].AsDouble());
            points[team] = points[team].AsDouble() + (next - paid_second) * rate;
        }
        paid_second = next;
    }

    private static double Deadline(GDictionary deadlines, string kind) =>
        deadlines.TryGetValue(kind, out var due) ? due.AsDouble() : 0;
    public double cooldown(GDictionary deadlines, string kind, double now)
        => Purchase.Remaining(now, Deadline(deadlines, kind));
    public bool available(WarUnitState? seat, string kind, bool training, bool locked,
        double now, GArray deadlines, GArray balances)
    {
        if (seat == null || locked || seat.hp <= 0 || seat.awaiting_deployment || (uint)seat.team >= 2 ||
            !_prices.TryGetValue(kind, out var price)) return false;
        using var team = deadlines[seat.team].AsGodotDictionary();
        return price.Allowed(training, now, Deadline(team, kind), balances[seat.team].AsDouble());
    }

    public void purchase(int team, string kind, double now, GDictionary deadlines, GArray balances)
    {
        var spec = _prices[kind];
        balances[team] = balances[team].AsDouble() - spec.Price;
        deadlines[kind] = now + spec.Cooldown;
    }

    public int last_tick(double age) => _wave.Last(age);
    public double pulse(GDictionary hits, int actor, Vector2 point, Vector2 center, int tick)
    {
        double distance = point.DistanceTo(center);
        if (distance > _wave.Radius) return 0;
        int count = hits.TryGetValue(actor, out var previous) ? previous.AsInt32() : 0;
        double amount = _wave.Pulse(distance, tick, count);
        if (amount > 0) hits[actor] = count + 1;
        return amount;
    }

    public double ray(Vector2 start, Vector2 direction, Vector2 center, double radius)
        => Intersect(start, direction, center, radius);

    public bool eligible(WarUnitState seat, bool deploying, bool foot, bool airborne,
        bool hands, bool ms, bool special, bool rightMount) =>
        hands && ms && !special && rightMount && (deploying || !seat.part_damage.ContainsKey("rightArm")) &&
        seat.hp > 0 && !foot && !seat.awaiting_deployment && seat.parked_by < 0 &&
        seat.entry_remaining <= 0 && !airborne;
}
