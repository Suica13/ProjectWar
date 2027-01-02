using System;
using Godot;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarWeaponController
{
    private const double MaxConvergence = Math.PI / 18, MaxThrowAngle = Math.PI * 2 / 9;

    public double converged_bearing(Vector2 center, Vector2 muzzle, Vector2 target, double bearing)
    {
        var forward = Vector2.FromAngle((float)bearing);
        var aim = target - center;
        if (!aim.IsFinite() || forward.Dot(aim) <= 0) return bearing;
        return Adjust(aim.Length() * forward - (muzzle - center), forward, bearing, MaxConvergence);
    }

    private static double Adjust(Vector2 ray, Vector2 forward, double bearing, double limit) =>
        forward.Dot(ray) <= 0 ? bearing : bearing + Math.Clamp((double)forward.AngleTo(ray), -limit, limit);

    private static string BarrelBone(GDictionary muzzle, int barrel)
    {
        using var mounts = Items(muzzle, "mounts");
        if (mounts == null || mounts.Count == 0) return Text(muzzle, "bone");
        using var entry = mounts[barrel % mounts.Count];
        using var socket = entry.AsGodotDictionary();
        return Text(socket, "bone");
    }

    public double launch_bearing(Vector2 origin, GDictionary gun, int barrel) => Bearing(origin, gun, barrel, null);

    private double Bearing(Vector2 origin, GDictionary gun, int barrel, bool? independent)
    {
        double angle = _state.body_facing();
        if (_state.turret_angles.Count != 0)
        {
            using var muzzle = Child(gun, "muzzle");
            angle += Number(_state.turret_angles, muzzle == null ? "" : BarrelBone(muzzle, barrel), 0);
        }
        if (independent ?? (Text(gun, "type") == "welder" || _scene.Call(Independent, gun).AsBool())) return angle;
        Vector2 center = _state.Body.Position, aim = _state.order_target;
        if (Text(gun, "template") == "tether_melee")
        {
            var forward = Vector2.FromAngle((float)angle);
            if (!aim.IsFinite() || forward.Dot(aim - center) <= 0) return angle;
            aim = _scene.Call(ThrowLead, origin, gun).AsVector2();
            return Adjust(aim - origin, forward, angle, MaxThrowAngle);
        }
        if (gun.TryGetValue("runtime_ground_target", out var point)) aim = point.AsVector2();
        return converged_bearing(center, origin, aim, angle);
    }

    private static double ThermalCost(GDictionary shot)
    {
        using var heat = Child(shot, HeatKey);
        return heat == null ? double.NaN : Number(heat, PerShot, 30);
    }

    private void SelectSurvivingMount(int index, GDictionary shot)
    {
        using var alternatives = Items(shot, "anyParts");
        if (alternatives == null || alternatives.Count == 0) return;
        using var muzzle = Child(shot, "muzzle");
        if (muzzle == null) return;
        using var mounts = Items(muzzle, "mounts");
        if (mounts == null) return;
        int current = _barrels[index].AsInt32();
        for (int attempt = 0; attempt < mounts.Count; ++attempt)
        {
            using var mount = mounts[current % mounts.Count];
            using var data = mount.AsGodotDictionary();
            var part = _state.mount_part(data, alternatives);
            if (!_state.part_damage.ContainsKey(part)) break;
            ++current;
        }
        _barrels[index] = current;
    }

    public bool barrel_blocked(GDictionary gun, int barrel)
    {
        using var muzzle = Child(gun, "muzzle");
        using var mounts = muzzle == null ? null : Items(muzzle, "mounts");
        if (mounts == null || (uint)barrel >= (uint)mounts.Count) return true;
        if (_state.part_damage.Count == 0) return false;
        using var mount = mounts[barrel];
        using var layer = _state.Display.Call("muzzle_layer", gun, mount);
        return _state.part_damage.ContainsKey(_state.LayerPart(layer.AsString()));
    }

    private static int LinkedMuzzles(GDictionary shot, bool wrist)
    {
        if (wrist || !Flag(shot, "simultaneousMounts") || shot.ContainsKey("irradiation")) return 1;
        using var muzzle = Child(shot, "muzzle");
        using var mounts = muzzle == null ? null : Items(muzzle, "mounts");
        return Math.Max(1, mounts?.Count ?? 0);
    }

    // Both immediate and delayed launches commit at this boundary. One
    // expenditure per linked salvo, one signal per emitting muzzle. A signal
    // can mutate the barrel, guidance or next shot before the next iteration.
    public void emit_round(int index, GDictionary payload, int station, int number, bool paid) =>
        Emit(index, payload, station, number, paid, null);

    private void Emit(int index, GDictionary payload, int station, int number, bool paid, bool? independent)
    {
        if ((uint)index >= (uint)_slots.Length || (!paid && !can_discharge(index))) return;
        int fixedBarrel = -1;
        if (_handling[index].FixedBarrels)
        {
            var barrels = Timing(index).Barrels;
            if ((uint)number >= (uint)barrels.Length) return;
            fixedBarrel = barrels[number];
            if (barrel_blocked(payload, fixedBarrel)) return;
        }
        using var copy = fixedBarrel < 0 ? null : payload.Duplicate();
        var shot = copy ?? payload;
        if (copy != null)
        {
            copy["fixed_barrel"] = fixedBarrel;
            _barrels[index] = fixedBarrel;
        }
        bool wrist = Flag(shot, SymmetricWrist);
        int side = wrist ? (int)Number(shot, "wrist_barrel", 0) : 0;
        if (wrist)
        {
            if (_state.part_damage.ContainsKey(side == 0 ? "leftArm" : "rightArm")) return;
            _state.Display.Call(WristFire, side, Timing(index).ShootingSpeed);
        }
        if (!paid && !discharge(index, ThermalCost(shot))) return;
        _timesVerified = false;
        if (Flag(shot, "individualTubes"))
            _barrels[index] = _slots[index].Capacity - rounds_left(index) - 1;
        else if (wrist) _barrels[index] = side;
        else if (copy == null && _state.part_damage.Count != 0) SelectSurvivingMount(index, shot);
        int count = LinkedMuzzles(shot, wrist);
        shot["runtime_slot"] = index;
        using var delivery = Child(shot, "delivery");
        bool wire = delivery != null && Text(delivery, "kind") == "wire";
        var battery = station < 0 ? null : Timing(index).Battery;
        for (int i = 0; i < count; ++i)
        {
            int cursor = _barrels[index].AsInt32();
            int barrel = station >= 0 ? battery!.barrel(station, number) : cursor;
            Vector2 origin = _state.Display.Call(Muzzle, index, barrel, station >= 0 ? number : barrel).AsVector2();
            double angle = Bearing(origin, shot, barrel, i == 0 ? independent : null);
            _barrels[index] = cursor + 1;
            // A linked salvo has one firing cue. Keep both projectiles and their muzzle FX.
            using var emitted = wire || i > 0 ? shot.Duplicate() : null;
            if (wire) emitted!["wire_barrel"] = barrel;
            if (i > 0) emitted!.Remove("sound");
            _actor.EmitSignal(ShotSignal, _actor, origin, Vector2.FromAngle((float)angle), emitted ?? shot);
        }
        if (!paid) finish_discharge(index);
    }
}
