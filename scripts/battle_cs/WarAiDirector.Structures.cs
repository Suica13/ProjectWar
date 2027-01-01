using System;
using Godot;
using GDictionary = Godot.Collections.Dictionary;
using Site = ProjectWar.Battle.BreachPolicy.Site;
using Facility = ProjectWar.Battle.BreachPolicy.Facility;
using Candidate = ProjectWar.Battle.BreachPolicy.Candidate;

namespace ProjectWar.Battle;

public partial class WarAiDirector
{
    private static readonly StringName TerrainQuery = "terrain_query", BuildingId = "building_id",
        Clear = "clear", Ground = "ground", Height = "combat_height";
    private readonly Candidate[] _sites = new Candidate[BreachPolicy.Rays];

    // Reuse the projectile system's live HQ exclusions and rooftop ray. Only
    // a certified empty corridor may bypass an exact physics query.
    public GDictionary obstacle(Node2D shots, WarProjectileQuery? query, WarUnitState unit, Vector2 point)
    {
        Vector2 start = unit.Body.Position;
        if (query != null && query.clear_corridor(start, point)) return new();
        using var ray = shots.Call(TerrainQuery, unit.Body, unit.team, start, point);
        return shots.GetWorld2D().DirectSpaceState.IntersectRay(ray.As<PhysicsRayQueryParameters2D>());
    }

    private static bool Flag(GDictionary data, string key, bool fallback = false) =>
        data.TryGetValue(key, out var value) ? value.AsBool() : fallback;

    private static Site ReadSite(GDictionary buildings, string id, int team, GDictionary towers)
    {
        if (id.Length == 0 || !buildings.TryGetValue(id, out var data)) return default;
        using (data)
        using (var b = data.AsGodotDictionary())
        {
            int owner = b.TryGetValue(BattleKey.Owner, out var side) ? side.AsInt32() : -1;
            if (owner < 0 || owner == team || Flag(b, "fixed") || b[BattleKey.Hp].AsDouble() <= 0) return default;
            Facility kind;
            if (Flag(b, "headquarters")) kind = Facility.Headquarters;
            else if (b.ContainsKey(BattleKey.ParentHq)) kind = Facility.Tower;
            else if (b.TryGetValue(BattleKey.Kind, out var raw))
            {
                using (raw)
                    kind = raw.AsString().StartsWith("wall", StringComparison.Ordinal) ? Facility.Wall :
                        towers.ContainsKey(raw) ? Facility.Tower : Facility.Other;
            }
            else return default;
            return new(id, b[BattleKey.Body].As<Node2D>().Position, kind, Flag(b, "online", true));
        }
    }

    private readonly record struct Hit(bool Present, Vector2 Position, Site Site);
    private static Hit Contact(GDictionary result, GDictionary buildings, int team, GDictionary towers)
    {
        if (result.Count == 0) return default;
        using var id = result[BattleKey.Collider].AsGodotObject().GetMeta(BuildingId, "");
        return new(true, result[BattleKey.Position].AsVector2(), ReadSite(buildings, id.AsString(), team, towers));
    }

    private readonly record struct WeaponView(WarUnitState Unit, WarBattleGrid Grid, GDictionary Plan,
        GDictionary Turret, GodotObject? Surface, Vector2 Size, Vector2 Origin)
    {
        internal bool Apply(Vector2 point, in Hit hit)
        {
            bool direct = !hit.Present || hit.Site.Hostile;
            if (direct && Surface != null)
            {
                using var altitude = Surface.Call(Height, Unit.Body);
                using var ground = Surface.Call(Ground, point);
                direct = Surface.Call(Clear, Origin, point, altitude, ground).AsBool();
            }
            Vector2 face = hit.Present ? hit.Position : point;
            var attack = new BreachPolicy.Attack(Origin, point, face, direct,
                !hit.Present || hit.Site.Kind == Facility.Headquarters, Unit.is_airborne(),
                Origin.DistanceTo(face), Origin.DistanceTo(point));
            return Unit.Weapons.AttackSite(Grid, Plan, Turret, Size, attack);
        }
    }

    // Combat.plan also requests a one-off shot at an explicit HQ position.
    public void attack(WarUnitState unit, WarBattleGrid grid, GDictionary plan, Vector2 point,
        GDictionary blocker, GDictionary buildings, GDictionary towers, GDictionary turret,
        GodotObject? surface, Vector2 size)
    {
        var guns = new WeaponView(unit, grid, plan, turret, surface, size, unit.Body.Position);
        guns.Apply(point, Contact(blocker, buildings, unit.team, towers));
    }

    // Borrowed scene references are confined to one decision. They never
    // enter the parallel target pass or persist into the next round.
    private readonly record struct Scan(WarAiDirector Director, WeaponView Guns, Node2D Shots, WarProjectileQuery? Query,
        GDictionary Buildings, GDictionary Towers, double Radius)
    {
        internal Hit Trace(Vector2 point)
        {
            using var hit = Director.obstacle(Shots, Query, Guns.Unit, point);
            return Contact(hit, Buildings, Guns.Unit.team, Towers);
        }

        internal bool Visible(string id, Vector2 center)
        {
            if (Guns.Origin.DistanceTo(center) > Radius) return false;
            var hit = Trace(center);
            return hit.Site.Id == id && Guns.Apply(center, hit);
        }
    }

    public void engage(WarUnitState unit, WarBattleGrid grid, GDictionary memory, GDictionary plan,
        Vector2 destination, bool hq, GDictionary blocker, Vector2 steering, Node2D shots,
        WarProjectileQuery? query, GDictionary buildings, Variant baseSites, GDictionary built,
        GDictionary towers, GDictionary turret, GodotObject? surface, Vector2 size, double sensor, double now)
    {
        Vector2 origin = unit.Body.Position;
        double radius = ObjectiveSelection.Reach(sensor);
        var guns = new WeaponView(unit, grid, plan, turret, surface, size, origin);
        var view = new Scan(this, guns, shots, query, buildings, towers, radius);
        bool scan = !memory.TryGetValue(BattleKey.StructureScan, out var due) || now >= due.AsDouble();
        string locked = memory.TryGetValue(BattleKey.StructureId, out var previous) ? previous.AsString() : "";
        if (locked.Length > 0)
        {
            var current = ReadSite(buildings, locked, unit.team, towers);
            if (!current.Hostile || !scan && current.Kind != Facility.Wall)
            {
                if (current.Hostile && view.Visible(locked, current.Position)) return;
                memory.Remove(BattleKey.StructureId);
                scan = true;
            }
        }
        var hit = Contact(blocker, buildings, unit.team, towers);
        if (!hit.Present && (hq || scan || locked.Length != 0))
            hit = view.Trace(hq ? destination : origin.MoveToward(destination, BreachPolicy.Breach));
        if (blocker.Count == 0 && !steering.IsZeroApprox() && (scan || locked.Length != 0) && !hit.Site.Hostile)
        {
            var ahead = view.Trace(origin + steering.Normalized() * BreachPolicy.Waypoint);
            if (ahead.Site.Hostile) hit = ahead;
        }
        if (hit.Site.Priority && guns.Apply(hit.Site.Position, hit))
        {
            memory[BattleKey.StructureId] = hit.Site.Id;
            return;
        }
        if (scan)
        {
            memory[BattleKey.StructureScan] = BreachPolicy.Refresh(now, unit.actor_id);
            memory.Remove(BattleKey.StructureId);
            // Preserve the original order when ratings match. Only rank
            // emplacement IDs, never all buildings or navigation cells.
            using var mounts = baseSites.AsGodotArray();
            int count = 0;
            for (int i = 0, n = mounts.Count; i < n; ++i)
            {
                using var item = mounts[i];
                using var mount = item.AsGodotDictionary();
                if (mount[BattleKey.Owner].AsInt32() == unit.team) continue;
                using var key = mount[BattleKey.Id];
                var site = ReadSite(buildings, key.AsString(), unit.team, towers);
                BreachPolicy.Rank(_sites, ref count, site, origin, radius);
            }
            foreach (var pair in built)
            {
                using var key = pair.Key;
                using var data = pair.Value;
                var site = ReadSite(built, key.AsString(), unit.team, towers);
                BreachPolicy.Rank(_sites, ref count, site, origin, radius);
            }
            for (int i = 0; i < count; ++i)
            {
                var candidate = _sites[i];
                if (!view.Visible(candidate.Id, candidate.Position)) continue;
                memory[BattleKey.StructureId] = candidate.Id;
                return;
            }
        }
        if (hit.Site.Kind == Facility.Headquarters) guns.Apply(hit.Position, hit);
        else if (hit.Site.Kind == Facility.Wall && guns.Apply(hit.Site.Position, hit))
            memory[BattleKey.StructureId] = hit.Site.Id;
        if (hq && !Flag(plan, "clear")) guns.Apply(destination, hit);
    }
}
