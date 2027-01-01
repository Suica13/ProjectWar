using Godot;
using System;

namespace ProjectWar.Battle;

/// <summary>Command rules for pilot, support and construction interactions.
/// The authoring scene owns asset IDs, line-of-sight queries and callbacks.
/// This layer only consumes numeric state, never a scene dictionary.</summary>
internal static class UnitInteractionRules
{
    internal readonly record struct Operator(bool Human, bool Parked, bool Pending, bool Mounted,
        bool Dead, bool Entering, bool Exiting, bool Recalling, bool Stunned, bool Clash,
        bool Tackling, bool Rolling, bool Attacking, bool Locked, bool Transformed, bool Active)
    {
        internal bool Transfer(bool ended, bool board, bool onFoot, double now, double next) =>
            !ended && Human && !Parked && !Mounted && !Pending && !Dead && !Entering && !Exiting &&
            board == onFoot && now >= next && !Recalling && !Stunned && !Clash && !Tackling && !Rolling &&
            !Attacking && !Locked && !Transformed && !Active;

        internal bool Dismount(bool authority) => authority && Mounted && !Dead && !Stunned && !Clash && !Tackling;
    }

    // Only the original launch consumes team strength. An abandoned machine
    // can change operators and teams without creating a second debit.
    internal enum LossKind { InSeat, Parked, Captured, Pilot }
    internal readonly record struct SortieLoss(LossKind Kind, int Hull, int Cost, bool Debit, int Team);
    internal static SortieLoss ResolveLoss(int actor, bool parked, bool onFoot, int reserved, int captured,
        int cost, int sortieCost, int team, Func<int, int> debt)
    {
        var kind = parked ? LossKind.Parked : captured >= 0 ? LossKind.Captured :
            onFoot ? LossKind.Pilot : LossKind.InSeat;
        int index = kind switch
        {
            LossKind.Parked => actor,
            LossKind.Captured => captured,
            _ => reserved
        };
        int payer = index >= 0 ? debt(index) : -1;
        bool debit = index >= 0 ? payer >= 0 : kind == LossKind.InSeat;
        if (kind == LossKind.Pilot && index >= 0) cost = sortieCost;
        return new(kind, index, cost, debit, payer >= 0 ? payer : team);
    }

    internal static bool BoardingCandidate(int requested, int hull, bool alive, bool entering, bool stunned,
        double distance, double limit, bool picked)
        => (requested < 0 || requested == hull) && alive && !entering && !stunned &&
           (distance < limit || distance == limit && !picked);

    internal static bool CanRide(bool space, bool mounted, bool cargo, bool returnAllowed,
        bool exiting, bool boarding, bool transformed, bool rolling, bool falling, bool airborne,
        bool vehicle, bool supported)
        => !space && !mounted && !cargo && returnAllowed && !exiting && !boarding && !transformed &&
           !rolling && !falling && !airborne && !vehicle && supported;

    internal enum Launch { Cancel, Wait, Board }
    internal static Launch CheckLaunch(bool valid, double now, double deadline)
        => !valid ? Launch.Cancel : now + 0.00001 >= deadline ? Launch.Board : Launch.Wait;

    internal static bool Serviceable(bool correctSite, bool online, double health, int owner, int team,
        double distanceSquared, double radius)
        => correctSite && online && health > 0 && owner == team && distanceSquared <= radius * radius;

    internal static bool CanPlace(bool beacon, bool space, bool airborne, Vector2 from, Vector2 point,
        Rect2 bounds, Vector2 size, double maxDistance, int amount, int cost)
        => !(beacon && space) && !airborne && point.IsFinite() && amount >= cost &&
           from.DistanceSquaredTo(point) <= maxDistance * maxDistance && new Rect2(Vector2.Zero, size).Encloses(bounds);

    internal static bool CanWork(bool building, int ammo, int cost, double health, double capacity,
        double ready, Vector2 from, Vector2 point, double reach, double swap, double facing)
        => (building ? ammo >= cost : health < capacity) && ready <= 0 && swap <= 0 &&
           from.DistanceTo(point) <= reach && Math.Abs(Mathf.AngleDifference(facing, from.AngleToPoint(point))) <= 1.2;

    internal readonly record struct Stroke(double Clock, bool Contact);
    internal static Stroke AdvanceStroke(double before, double dt, double duration, double phase)
    {
        bool tap = Math.Floor(before / duration + 1.0 - phase) != Math.Floor((before + dt) / duration + 1.0 - phase);
        return new(Mathf.PosMod(before + dt, duration * 2), tap);
    }

    internal readonly record struct Build(int Strokes, double Hp, bool Finished);
    internal static Build Assemble(int strokes, int required, double health, double capacity)
    {
        // A damaged site commissions on its last stroke. Repairs later
        // restore lost hull without issuing the construction score again.
        double now = Math.Min(capacity, health + (capacity - 1.0) / required);
        bool complete = ++strokes >= required;
        if (complete && now > capacity - 0.01) now = capacity;
        return new(strokes, now, complete);
    }
}
