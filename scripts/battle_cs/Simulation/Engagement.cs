using System;
using Godot;

namespace ProjectWar.Battle;

// Only value fields and arrays. Vector2 here is the managed math struct.
// One read set per AI order. Neither selecting a slot nor aiming fires a shot.
internal sealed class Engagement
{
    internal struct Mount
    {
        internal bool Ranged, Sniper, Mortar, GroundOnly, Bomb, Counter, Auto, Fed;
        internal double Rate, Range, Minimum, Speed, MeleeReach, SwitchTime, Charge,
            Lock, MortarLead, BombGravity, Blast, Safety, CounterRange;
    }

    internal struct Availability
    {
        internal bool Ready, Stock, LockedOn, Cooled, Safe, BombAligned;
        internal Vector2 Muzzle, Heading, Intercept;
    }

    internal record struct Order(Vector2 Aim, Vector2 Move, Vector2 Destination, Vector2 Target,
        int Slot, int Artillery, bool Clear, bool Scoped, bool Fire, bool Secondary, bool Guard,
        bool Perceived, bool Braking, bool Breach, double WeaponUntil);

    internal int Id, Current, SecondarySlot, Personality;
    internal int[] Main = [];
    internal Mount[] Guns = [];
    internal Availability[] Live = [];
    internal Vector2 Position, Target, Velocity, EnemyVelocity, Goal;
    internal bool Space, Vehicle, Airborne, MeleeContact, EnemySwing, Swinging, Held, HeldSub,
        Firing, Channeling, Locked, Switching, Attacking, Retreat, Visible, Reacted, Direct, PathBlocked;
    internal double Height, EnemyHeight, Now, WeaponUntil, ForwardSpeed, Drag, Cruise, Distance,
        Charging, ChargingSub, SniperLead, SniperError, OrdinaryError;
    internal Order Result;

    // Throws and bombardment are checked against the same pre-move friendly
    // roster. The blast circle includes the firing unit.
    internal Vector2 BlastPoint(int index)
    {
        ref readonly var w = ref Guns[index];
        if (!w.Bomb) return index == SecondarySlot ? Target : Target + EnemyVelocity * (float)w.MortarLead;
        ref var live = ref Live[index];
        double height = Math.Max(0, Height - 3);
        float time = (float)Math.Sqrt(2 * height / w.BombGravity);
        Vector2 landing = live.Muzzle + Velocity * time;
        live.Intercept = Target + EnemyVelocity * time;
        double radius = Math.Max(40, w.Blast * 0.7);
        live.BombAligned = height > 10 && EnemyHeight <= 15 && Velocity.LengthSquared() > 100 &&
            landing.DistanceSquaredTo(live.Intercept) < radius * radius;
        return landing;
    }

    private int Choose()
    {
        if (Locked) return Current;
        bool ranged = false;
        for (int i = 0; i < Guns.Length; i++)
            if (Live[i].Stock && Guns[i].Fed && Guns[i].Ranged) { ranged = true; break; }
        int selected = Current, bomb = -1;
        double best = double.NegativeInfinity;
        foreach (int i in Main)
        {
            ref readonly var w = ref Guns[i];
            ref readonly var live = ref Live[i];
            if (!(live.Stock || live.Ready) || w.Counter && !EnemySwing) continue;
            bool close = !w.Ranged && Distance <= w.MeleeReach;
            if (!w.Ranged && (!MeleeContact || !live.Ready || ranged && !close)) continue;
            if (w.Mortar && Distance < w.Minimum || Airborne && w.GroundOnly) continue;
            if (w.Bomb)
            {
                if (Height <= 13 || Airborne) continue;
                if (live.Ready && live.BombAligned) bomb = i;
            }
            double value = w.Rate;
            if (!live.Ready) value *= 0.001;
            if (!w.Ranged) value *= close ? Personality == 0 ? 5 : Personality == 1 ? 1.6 : 2.6 : 0.01;
            else if (!w.Bomb && Distance > w.Range) value *= 0.05;
            else if (Personality == 1) value *= 1.35;
            if (w.Sniper && Distance < 400) value *= 0.35;
            if (w.Mortar) value *= Distance > 1000 ? 1.5 : 0.5;
            if (i == Current) value *= 1.2;
            if (value > best) { best = value; selected = i; }
        }
        if (bomb >= 0) selected = bomb;
        ref readonly var current = ref Guns[Current];
        bool usable = Live[Current].Ready &&
            (current.Ranged || MeleeContact && (!ranged || Distance <= current.MeleeReach || Swinging)) &&
            (bomb < 0 || bomb == Current) && (!current.Mortar || Distance >= current.Minimum) &&
            (!Airborne || !current.GroundOnly);
        return usable && (Switching || Attacking || Now < WeaponUntil) ? Current : selected;
    }

    internal bool Trigger(int index, double distance, bool secondary)
    {
        ref readonly var w = ref Guns[index];
        if (!Live[index].Ready || distance > w.Range + 20) return false;
        if (w.Charge > 0) return (secondary ? ChargingSub : Charging) < w.Charge;
        if (w.Lock > 0 && !Live[index].LockedOn) return false;
        return w.Auto || !(secondary ? HeldSub : Held);
    }

    internal void Plan()
    {
        int index = Choose();
        ref readonly var w = ref Guns[index];
        ref readonly var live = ref Live[index];
        double hold = index == Current ? 0 : Now + Math.Max(0.8, w.SwitchTime + Math.Max(w.Charge, w.Lock) + 0.25);
        var offset = Target - Position;
        bool perceived = Visible && Reacted;
        bool breach = perceived && !Retreat && !w.Mortar && !w.Bomb && !Direct;
        bool clear = perceived && (w.Mortar || Direct && !(PathBlocked && (!w.Ranged || Distance > w.Range)));
        double lead = Math.Min(0.6, Distance / Math.Max(500, w.Speed));
        var aim = offset + EnemyVelocity * (float)lead * (float)(w.Sniper ? SniperLead : 0.65);
        aim = aim.Rotated((float)((w.Sniper ? SniperError : OrdinaryError) * (Math.PI / 180) *
            Math.Sin(Now * 1.7 + Id * 2.39)));
        var point = Position + aim;
        bool scoped = w.Sniper && Direct && Distance > 400 && !Retreat;
        bool fire = false, secondary = false;
        int artillery = -1;
        if (w.Mortar)
        {
            point = Target + EnemyVelocity * (float)w.MortarLead;
            aim = point - Position;
            if (clear && !Retreat && !Airborne && live.Ready && live.Cooled && !Attacking &&
                aim.Length() + 0.001 >= w.Minimum && aim.Length() <= w.Range + 0.001 && live.Safe)
                artillery = index;
        }
        else if (clear && live.Heading.Dot(aim.Normalized()) > (!w.Ranged ? 0.5 : w.Sniper ? 0.995 : 0.92))
            fire = w.Ranged ? Trigger(index, Distance, false) && !(Airborne && w.GroundOnly)
                : MeleeContact && live.Ready && !Firing && Distance < w.MeleeReach;

        if (SecondarySlot >= 0)
        {
            ref readonly var sub = ref Guns[SecondarySlot];
            ref readonly var status = ref Live[SecondarySlot];
            if (sub.Mortar)
            {
                if (artillery < 0 && perceived && !Retreat && Distance >= sub.Minimum && Distance <= sub.Range &&
                    !Airborne && status.Ready && status.Cooled && !Attacking && status.Safe)
                {
                    artillery = SecondarySlot;
                    point = Target;
                    fire = false;
                }
            }
            else if ((sub.Ranged || MeleeContact) && !(Airborne && sub.GroundOnly))
                secondary = Direct && Reacted && status.Heading.Dot(offset.Normalized()) > 0.92 &&
                    Trigger(SecondarySlot, Distance, true);
        }

        bool guard = Distance < (Personality == 1 ? 340 : 290) && EnemySwing && !Swinging;
        bool braking = false;
        var move = Vector2.Zero;
        if (!Retreat && clear) move = Maneuver(w, offset.Normalized(), out braking);
        if (!Retreat && w.Bomb)
        {
            point = live.Intercept;
            aim = point - Position;
            move = aim.Normalized();
            scoped = false;
            clear = true;
            fire = perceived && Trigger(index, 0, false) && live.BombAligned && live.Safe;
        }
        if (w.Counter)
        {
            guard = false;
            fire &= EnemySwing && clear && Distance <= w.CounterRange;
        }
        if (Channeling || artillery >= 0) { move = default; fire = secondary = false; }
        Result = new(aim, move, Retreat ? Goal : Target, point, index, artillery, clear, scoped,
            fire, secondary, guard, perceived, braking, breach, hold);
    }

    private Vector2 Maneuver(in Mount w, Vector2 radial, out bool braking)
    {
        double desired = w.Ranged ? Math.Min(950, w.Range * (Personality == 0 ? 0.52 : Personality == 1 ? 0.78 : 0.72))
                                  : w.Range * 0.65;
        if (w.Sniper) desired = w.Range * 0.82;
        if (w.Mortar) desired = Math.Max(w.Minimum + 100, w.Range * 0.78);
        double approach = Distance;
        braking = false;
        if (Space)
        {
            approach += (EnemyVelocity - Velocity).Dot(radial) * Math.Min(0.8, Drag);
            braking = Math.Abs(approach - desired) < Math.Max(140, ForwardSpeed * 0.4);
        }
        var move = Vector2.Zero;
        if (!w.Ranged)
        {
            double hold = Math.Min(desired, w.MeleeReach * 0.55), gap = approach - hold;
            braking = gap < 160 || Distance < hold + 55;
            if (gap > 18 && Distance > hold) move = radial * (float)Math.Clamp(gap / 100, 0.2, 1);
        }
        else if (approach > desired + 100) move = radial;
        else if (approach < desired - 140 && !Vehicle) move = -radial;
        else if (!Vehicle && !w.Sniper && !w.Mortar && Distance > 300)
        {
            double phase = (Now + Id * 0.71) % 5;
            if (phase % 2.5 < 0.8) move = radial.Orthogonal() * (phase < 2.5 ? 0.65f : -0.65f);
        }
        if (Space && !Vehicle && (!w.Ranged || Distance <= 300))
        {
            var lateral = radial.IsZeroApprox() ? Velocity : Velocity.Slide(radial);
            var correction = lateral / (float)Math.Max(60, Cruise);
            move = (move - correction.LimitLength(0.72f)).LimitLength();
        }
        return move;
    }
}
