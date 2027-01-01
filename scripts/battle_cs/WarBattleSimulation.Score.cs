using System;
using Godot;
using GDictionary = Godot.Collections.Dictionary;
using GArray = Godot.Collections.Array;

namespace ProjectWar.Battle;

// Ordered settlement of live combat events. MatchRules carries the numerical
// rules. Never cache a dictionary here: host migration replaces entire ledgers.
public partial class WarBattleSimulation
{
    private static class Ledger
    {
        internal static bool Open(Node world) => world.Get("is_authority").AsBool() && !world.Get("ended").AsBool();
        internal static WarUnitState Seat(GodotObject actor) => actor.Get("state_kernel").As<WarUnitState>();
        internal static GDictionary Map(GodotObject owner, string property)
        {
            using var item = owner.Get(property);
            return item.AsGodotDictionary();
        }
        internal static GArray List(GodotObject owner, string property)
        {
            using var item = owner.Get(property);
            return item.AsGodotArray();
        }
        internal static GDictionary Group(GDictionary map, Variant key)
        {
            if (!map.TryGetValue(key, out var record))
            {
                var created = new GDictionary();
                map[key] = created;
                return created;
            }
            using (record) return record.AsGodotDictionary();
        }
        internal static double Get(GDictionary map, Variant key, double otherwise = 0) =>
            map.TryGetValue(key, out var value) ? value.AsDouble() : otherwise;
        internal static int Round(double n) => (int)Math.Round(n, MidpointRounding.AwayFromZero);
        internal static string Category(GDictionary weapon) => weapon.TryGetValue("category", out var category) ? category.AsString() : "";
        internal static string Category(GodotObject actor)
        {
            using var shot = actor.Call("weapon_data");
            using var weapon = shot.AsGodotDictionary();
            return Category(weapon);
        }
        internal static void Task(Node world, GodotObject source, string metric, GodotObject? victim,
            string category, int amount = 1, string building = "") =>
            world.Call("_task_event", source, metric, victim == null ? default(Variant) : victim, category, amount, building);

        internal static void Count(Node world, WarUnitState actor, string key)
        {
            using var stats = Stats(world, actor);
            stats[key] = stats[key].AsInt32() + 1;
        }

        internal static GDictionary Stats(Node world, WarUnitState actor)
        {
            using var table = Map(world, "match_stats");
            int id = actor.actor_id;
            if (table.TryGetValue(id, out var current))
            {
                using (current) return current.AsGodotDictionary();
            }
            var row = new GDictionary
            {
                ["id"] = id, ["name"] = actor.Body.Call("pilot_label"), ["team"] = actor.team,
                ["kills"] = 0, ["deaths"] = 0, ["assists"] = 0, ["points"] = 0
            };
            table[id] = row;
            return row;
        }

        internal static void Award(Node world, WarUnitState actor, string name, double amount, GDictionary details)
        {
            if (!Open(world) || amount <= 0 && name != "friendlyLoss") return;
            using var stats = Stats(world, actor);
            double total = stats["points"].AsDouble() + amount;
            stats["points"] = total;
            world.Get("economy").AsGodotObject().Call("record_score", actor.actor_id, total);
            details["score"] = amount; // The wire codec expects String keys.
            world.EmitSignal("combat_event", actor.Body, name, details);
        }
        internal static void Award(Node world, WarUnitState actor, string name, double amount, string key, Variant value)
        {
            using var info = new GDictionary { [key] = value };
            Award(world, actor, name, amount, info);
        }
    }

    public GDictionary score_row(Node world, WarUnitState actor) => Ledger.Stats(world, actor);
    public void award_score(Node world, WarUnitState actor, string name, double points, GDictionary details) =>
        Ledger.Award(world, actor, name, points, details);

    public void repair_ally(Node world, WarUnitState actor, WarUnitState target, double amount, double maximum)
    {
        if (!Ledger.Open(world) || actor.team != target.team || target.hp <= 0 || amount <= 0) return;
        double restored = Math.Min(amount, maximum - target.hp);
        if (restored <= 0) return;
        target.hp += restored;
        if (target == actor || target.parked_by == actor.actor_id) return;
        using var stats = Ledger.Stats(world, actor);
        var credit = MatchRules.Repair(Ledger.Get(stats, "repair_progress"), restored);
        stats["repair_progress"] = credit.Remainder;
        if (credit.Points <= 0) return;
        using var details = new GDictionary();
        Ledger.Award(world, actor, "repairScore", credit.Points, details);
    }

    public void interrupt_supply(Node world, WarUnitState victim, GodotObject? attacker, bool combatant)
    {
        if (attacker == null || !Ledger.Open(world) || attacker.Get("team").AsInt32() == victim.team ||
            victim.hp <= 0 || victim.is_player || victim.owner_peer != 0 || victim.parked_by >= 0) return;
        var ai = world.Get("ai").AsGodotObject();
        ai.Call("under_fire", victim.Body);
        if (!combatant) return;
        using var idle = Ledger.Map(world, "supply_idle");
        if (!victim.supplying && Ledger.Get(idle, victim.actor_id) <= 0 &&
            !ai.Call("defending_supply", victim.Body).AsBool()) return;
        victim.supplying = false;
        idle[victim.actor_id] = 0.0;
        victim.Weapons.supply_elapsed = 0;
        ai.Call("interrupt_supply", victim.Body, attacker);
    }

    public void confirm_hit(Node world, WarUnitState attacker, GDictionary weapon, int victim)
    {
        if (!attacker.is_player && attacker.owner_peer <= 0) return;
        using var recent = Ledger.Map(world, "last_confirm");
        if (elapsed - Ledger.Get(recent, attacker.actor_id, -1) < .055) return;
        recent[attacker.actor_id] = elapsed;
        bool silent = weapon.ContainsKey("melee_stage") ||
            weapon.TryGetValue("type", out var type) && type.AsString() is "melee" or "tackle";
        using var details = new GDictionary { ["victim"] = victim, ["silent"] = silent };
        world.EmitSignal("combat_event", attacker.Body, "hitConfirm", details);
    }

    public void record_damage(Node world, WarUnitState victim, WarUnitState? attacker, double damage,
        string category, GDictionary weapon)
    {
        if (!Ledger.Open(world)) return;
        int id = victim.actor_id;
        if (attacker == null)
        {
            if (victim.hp > 0 || !weapon.TryGetValue("tower_builder", out var builder)) return;
            int slot = builder.AsInt32();
            using var actors = Ledger.List(world, "actors");
            if ((uint)slot >= (uint)actors.Count || Ledger.Seat(actors[slot].AsGodotObject()).team == victim.team) return;
            using var table = Ledger.Map(world, "damage_contributors");
            using var credits = Ledger.Group(table, id);
            credits[slot] = category;
            return;
        }
        if (attacker.team == victim.team) return;
        if (damage > 0)
        {
            interrupt_supply(world, victim, attacker.Body, true);
            if (weapon.Count != 0) confirm_hit(world, attacker, weapon, id);
        }
        using var contributors = Ledger.Map(world, "damage_contributors");
        using var group = Ledger.Group(contributors, id);
        group[attacker.actor_id] = category;
        if (damage > 0) Ledger.Task(world, attacker.Body, "damage", victim.Body, category, Ledger.Round(damage));
    }

    public void score_destroyed(Node world, WarUnitState actor, WarUnitState? attacker)
    {
        if (!Ledger.Open(world)) return;
        var pilots = world.Get("pilots").AsGodotObject();
        using var result = pilots.Call("on_death", world, actor.Body);
        using var loss = result.AsGodotDictionary();
        int id = actor.actor_id;
        using var contributors = Ledger.Map(world, "damage_contributors");
        if (loss.Count == 0) { contributors.Remove(id); return; }
        var target = loss["target"].AsGodotObject();
        int cost = loss["cost"].AsInt32();
        using var formations = Ledger.Map(world, "ai_formations");
        if (formations.TryGetValue(id, out var entry))
        {
            using var formation = entry.AsGodotDictionary();
            using var ready = formation["ready"].AsGodotArray();
            ready[formation["active"].AsInt32()] = elapsed + world.Call("repair_delay", actor.team, cost).AsDouble();
        }
        var operation = world.Get("operation").AsGodotObject();
        if (actor.parked_by < 0) operation?.Call("died", actor.Body);
        if (actor.parked_by < 0) Ledger.Count(world, actor, "deaths");
        var player = world.Get("player").AsGodotObject();
        if (attacker != null && attacker != actor)
        {
            using var identity = pilots.Call("score_identity", target);
            using var model = identity.AsGodotDictionary();
            using var unit = model["unit"].AsGodotDictionary();
            if (attacker.team == actor.team)
                Ledger.Award(world, attacker, "friendlyLoss", -.5 * cost, "name", unit["name"]);
            else
            {
                Ledger.Count(world, attacker, "kills");
                Ledger.Award(world, attacker, "killScore", cost * MatchRules.Kill, "name", unit["name"]);
                if (attacker.Body == player || attacker.owner_peer > 0)
                {
                    using var defeat = Ledger.Map(actor.Body, "defeat_weapon");
                    string category = Ledger.Category(defeat);
                    if (category.Length == 0)
                    {
                        using var source = Ledger.Map(attacker.Body, "model");
                        if (source.TryGetValue("weapons", out var weapons))
                        {
                            using var guns = weapons.AsGodotArray();
                            if ((uint)attacker.slot < (uint)guns.Count)
                            {
                                using var gun = guns[attacker.slot].AsGodotDictionary();
                                category = Ledger.Category(gun);
                            }
                        }
                    }
                    Ledger.Task(world, attacker.Body, "kills", target, category);
                }
            }
        }
        if (contributors.TryGetValue(id, out var values))
        {
            using var assists = values.AsGodotDictionary();
            using var actors = Ledger.List(world, "actors");
            foreach (var pair in assists)
            {
                int slot = pair.Key.AsInt32();
                if ((uint)slot >= (uint)actors.Count) continue;
                var helper = Ledger.Seat(actors[slot].AsGodotObject());
                if (helper == attacker || helper.team == actor.team) continue;
                Ledger.Count(world, helper, "assists");
                Ledger.Award(world, helper, "assistScore", cost, "victim", id);
                Ledger.Task(world, helper.Body, "kills_assists", target, pair.Value.AsString());
            }
            contributors.Remove(id);
        }
        using var scores = Ledger.List(world, "score");
        int enemy = 1 - actor.team, team = loss["team"].AsInt32();
        scores[enemy] = scores[enemy].AsInt32() + 1;
        using var gauge = Ledger.List(world, "gauge");
        var front = world.Get("breakthrough").AsGodotObject();
        if (loss["debit"].AsBool() && (front == null || team == front.Get("attacker").AsInt32()))
            gauge[team] = Math.Max(0, gauge[team].AsInt32() - cost);
        world.Set("kills", world.Get("kills").AsInt32() + 1);
        world.Call("_play_loss", actor.Body, attacker != null && attacker.Body == player && attacker.team != actor.team);
        world.EmitSignal("score_changed");
        if (operation == null && gauge[team].AsInt32() <= 0) world.Call("finish_match");
    }

    public void defense_hit(Node world, GDictionary building, WarUnitState attacker,
        GDictionary weapon, string kind, int cost)
    {
        int owner = building["owner"].AsInt32();
        if (!Ledger.Open(world) || attacker.team == owner) return;
        confirm_hit(world, attacker, weapon, -1);
        if (cost <= 0 || building.TryGetValue("online", out var online) && !online.AsBool() ||
            building.TryGetValue("bounty_paid", out var paid) && paid.AsBool()) return;
        using var assists = Ledger.Group(building, "defense_contributors");
        if (building["hp"].AsDouble() > 0)
        {
            assists[attacker.actor_id] = true;
            return;
        }
        building["bounty_paid"] = true;
        Ledger.Award(world, attacker, "structureScore", cost * MatchRules.Kill, "kind", kind);
        using var actors = Ledger.List(world, "actors");
        foreach (var pair in assists)
        {
            int slot = pair.Key.AsInt32();
            if ((uint)slot >= (uint)actors.Count) continue;
            var helper = Ledger.Seat(actors[slot].AsGodotObject());
            if (helper != attacker && helper.team != owner)
                Ledger.Award(world, helper, "structureAssistScore", cost, "kind", kind);
        }
        building.Remove("defense_contributors");
        world.EmitSignal("score_changed");
    }

    public void base_strength(GArray gauge, GArray remainder, int team, double share, double fraction)
    {
        var loss = MatchRules.Gauge(share, fraction, remainder[team].AsDouble(), gauge[team].AsInt32());
        remainder[team] = loss.Fraction;
        gauge[team] = loss.Remaining;
    }

    public void base_hit(Node world, string id, int team, double damage, WarUnitState attacker, GDictionary weapon)
    {
        if (!Ledger.Open(world) || attacker.team == team) return;
        if (damage > 0) confirm_hit(world, attacker, weapon, -1);
        using var threat = Ledger.Map(world, "base_threat_until");
        threat[team] = elapsed + 15;
        if (damage > 0)
            Ledger.Task(world, attacker.Body, "damage", null, Ledger.Category(attacker.Body), Ledger.Round(damage), "main_base");
        using var buildings = Ledger.Map(world.Get("city").AsGodotObject(), "buildings");
        using var hq = buildings[id].AsGodotDictionary();
        double maximum = hq["max_hp"].AsDouble();
        using var ledger = Ledger.Map(world, "hq_contributions");
        using var group = Ledger.Group(ledger, id);
        var credit = MatchRules.BaseDamage(maximum, Ledger.Get(group, attacker.actor_id), damage);
        group[attacker.actor_id] = credit.Total;
        if (credit.Points > 0) Ledger.Award(world, attacker, "baseDamageScore", credit.Points, "base", id);
        world.Call("_deduct_hq_strength", team, .5 * damage / maximum);
        world.EmitSignal("score_changed");
        using var gauge = Ledger.List(world, "gauge");
        // A fatal hit must settle destruction credit before saving results.
        if (world.Get("operation").AsGodotObject() == null && gauge[team].AsInt32() <= 0 && hq["hp"].AsDouble() > 0)
            world.Call("finish_match");
    }

    public void base_destroyed(Node world, string id, int team, WarUnitState? attacker)
    {
        if (!Ledger.Open(world)) return;
        using var paid = Ledger.Map(world, "hq_rewards_paid");
        if (paid.ContainsKey(id)) return;
        paid[id] = true;
        world.Call("_deduct_hq_strength", team, .5);
        if (attacker != null)
            Ledger.Task(world, attacker.Body, "kills", null, Ledger.Category(attacker.Body), 1, "main_base");
        using var buildings = Ledger.Map(world.Get("city").AsGodotObject(), "buildings");
        using var hq = buildings[id].AsGodotDictionary();
        double maximum = hq["max_hp"].AsDouble();
        using var ledger = Ledger.Map(world, "hq_contributions");
        if (ledger.TryGetValue(id, out var participants))
        {
            using var group = participants.AsGodotDictionary();
            using var actors = Ledger.List(world, "actors");
            foreach (var entry in actors)
            {
                var actor = Ledger.Seat(entry.AsGodotObject());
                if (actor.team != team && MatchRules.AssistedBase(Ledger.Get(group, actor.actor_id), maximum))
                    Ledger.Award(world, actor, "baseScore", MatchRules.BaseBonus, "base", id);
            }
        }
        using var gauge = Ledger.List(world, "gauge");
        if (!world.Call("_any_living_hq", team).AsBool()) gauge[team] = 0;
        world.EmitSignal("score_changed");
        if (world.Get("operation").AsGodotObject() == null && gauge[team].AsInt32() <= 0)
            world.Call("finish_match");
    }
}
