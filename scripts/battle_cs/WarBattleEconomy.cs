using Godot;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// Network snapshots replace the ledger by value. Never cache an entry across a
// deployment, a host migration, or a change of pilot.
public partial class WarBattleEconomy : RefCounted
{
    public GDictionary accounts { get; set; } = new();
    public GDictionary rates { get; set; } = new();
    public GArray tactical_points { get; set; } = new() { 0, 0 };
    public int personal_slots { get; set; }
    public int kill_value => MatchRules.Kill;
    public int capture_value => MatchRules.Capture;
    public int sortie_value => MatchRules.Sortie;

    private static GDictionary NewAccount() => new() { ["income"] = 0.0, ["spent"] = 0.0,
        ["paid"] = 0, ["base"] = false };

    public void initialize(GArray actors)
    {
        accounts.Clear();
        foreach (var item in actors)
        {
            var unit = item.AsGodotObject();
            if (!unit.Get("is_player").AsBool() && unit.Get("owner_peer").AsInt64() <= 0) continue;
            using var entry = NewAccount();
            accounts[unit.Get("actor_id").AsInt32()] = entry;
        }
    }

    public void reinforce(int id, double elapsed)
    {
        using var entry = NewAccount();
        entry["base"] = true;
        entry["joined_at"] = elapsed;
        accounts[id] = entry;
    }

    private double Balance(GDictionary entry) =>
        rates["opening"].AsInt32() + entry["income"].AsDouble() - entry["spent"].AsDouble();

    public double balance(int id)
    {
        using var entry = accounts[id].AsGodotDictionary();
        return Balance(entry);
    }

    public bool at_base(int id)
    {
        if (!accounts.TryGetValue(id, out var account)) return false;
        using var entry = account.AsGodotDictionary();
        return entry["base"].AsBool();
    }

    public int price(int slot, int cost) => slot >= personal_slots ? 0 : cost * MatchRules.Sortie;
    public bool affordable(int id, int slot, int cost) => !accounts.ContainsKey(id) || price(slot, cost) <= balance(id);

    public bool deploy(int id, int slot, int cost)
    {
        if (!accounts.TryGetValue(id, out var account)) return true;
        using var entry = account.AsGodotDictionary();
        int fee = price(slot, cost);
        if (fee > Balance(entry)) return false;
        entry["spent"] = entry["spent"].AsDouble() + fee;
        entry["paid"] = fee;
        entry["base"] = false;
        return true;
    }

    public bool recall(int id)
    {
        if (!accounts.TryGetValue(id, out var account)) return false;
        using var entry = account.AsGodotDictionary();
        if (entry["base"].AsBool()) return false;
        entry["spent"] = entry["spent"].AsDouble() - 0.5 * entry["paid"].AsInt32();
        entry["paid"] = 0;
        entry["base"] = true;
        return true;
    }

    public void record_score(int id, double points)
    {
        if (!accounts.TryGetValue(id, out var account)) return;
        using var entry = account.AsGodotDictionary();
        entry["income"] = points;
    }

    public GDictionary settle(int winner, GArray actors, double elapsed)
    {
        var receipts = new GDictionary();
        foreach (var pair in accounts)
        {
            int id = pair.Key.AsInt32();
            using var entry = pair.Value.AsGodotDictionary();
            using var actor = actors[id];
            using var record = actor.VariantType == Variant.Type.Dictionary ? actor.AsGodotDictionary() : null;
            bool won = (record == null ? actor.AsGodotObject().Get("team") : record["team"]).AsInt32() == winner;
            var income = entry["income"];
            var spent = entry["spent"];
            var receipt = MatchRules.Settle(rates["opening"].AsDouble(), rates[won ? "win" : "other"].AsDouble(),
                income.AsDouble(), spent.AsDouble(), entry.TryGetValue("joined_at", out var joined) ? joined.AsDouble() : -1, elapsed);
            using var data = new GDictionary { ["opening"] = receipt.Opening, ["income"] = income,
                ["spent"] = spent, ["bonus"] = receipt.Bonus, ["total"] = receipt.Total };
            receipts[id] = data;
        }
        return receipts;
    }
}
