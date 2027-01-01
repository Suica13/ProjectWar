using Godot;
using System;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// Uses the same typed mounts, part restrictions, ammunition clock and trigger
// as the mobile-unit planner. A mortar aims at the center, direct fire at
// the exposed face. Never start a barrage without a fresh ally safety check.
public partial class WarWeaponController
{
    internal bool AttackSite(WarBattleGrid grid, GDictionary plan, GDictionary turret, Vector2 size,
        in BreachPolicy.Attack attack)
    {
        var row = _engagement;
        var choice = new BreachPolicy.Selection { Index = -1, Score = double.NegativeInfinity };
        foreach (int i in _enabled)
        {
            bool sub = i == _state.secondary_slot;
            if (!sub && Array.IndexOf(row.Main, i) < 0) continue;
            ref readonly var gun = ref row.Guns[i];
            if (!attack.Supports(gun) || !has_round(i) || damage_blocked(i)) continue;
            using var data = Active(i);
            if (Flag(data, "disabled") || Flag(data, "placeholder") ||
                Text(data, "id") is ResourceTool or "Pilot_Welder" or "none") continue;
            if (gun.Mortar)
            {
                var point = attack.Point;
                if (point.X < 0 || point.Y < 0 || point.X > size.X || point.Y > size.Y ||
                    attack.Origin.DistanceSquaredTo(point) > gun.Range * gun.Range ||
                    grid.ally_in_blast(point, gun.Safety, _state.team)) continue;
            }
            choice.Consider(i, gun, sub);
        }
        int slot = choice.Index;
        if (slot < 0) return false;
        ref readonly var selected = ref row.Guns[slot];
        var aim = selected.Mortar ? attack.Point : attack.Face;
        var offset = aim - attack.Origin;
        bool scoped = selected.Sniper && attack.Distance > 400;
        if (!choice.Secondary) plan["slot"] = slot;
        plan["aim"] = offset;
        plan["target"] = aim;
        plan["move"] = Vector2.Zero;
        plan["clear"] = true;
        plan["distance"] = attack.Distance;
        plan["structure"] = true;
        plan["scoped"] = scoped;
        if (selected.Mortar)
        {
            if (ReadyAt(slot) <= 0 && !attacking) plan["artillery_slot"] = slot;
            return true;
        }
        double angle = _state.facing;
        if (turret.TryGetValue(_turretBones[slot], out var rotation)) angle += rotation.AsDouble();
        bool aligned = Vector2.FromAngle((float)angle).Dot(offset.Normalized()) > (scoped ? 0.995 : 0.97);
        bool fire = aligned && (selected.Ranged
            ? ai_trigger(slot, attack.Distance, choice.Secondary, true, 0)
            : !(choice.Secondary ? _state.order_secondary : _state.order_fire));
        plan[choice.Secondary ? "secondary" : "fire"] = fire;
        return true;
    }
}
