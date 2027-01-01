using Godot;
using System;

namespace ProjectWar.Battle;

/// <summary>Support rules from common authored settings. Only the scene
/// adapters touch a room, Godot collections, controllers or the map.</summary>
internal static class StrategicRules
{
    internal readonly record struct Income(double Base, double Deficit)
    {
        internal double Rate(bool advancing, double gauge, double opposing) =>
            Base + (!advancing && gauge < opposing ? Deficit : 0);
        internal static int Second(double now) => (int)Math.Floor(now + 0.00001);
    }

    internal readonly record struct Purchase(int Price, double Cooldown)
    {
        internal static double Remaining(double now, double ready)
        {
            double left = ready - now;
            return left > 0.00001 ? left : 0;
        }
        internal bool Allowed(bool training, double now, double ready, double balance) =>
            training || (Remaining(now, ready) == 0 && balance >= Price);
    }

    internal struct Interference
    {
        internal Vector2 Center, Previous;
        internal double Time, PreviousTime;
        internal bool Inside;
        private double _squared;

        internal void SetRadius(double radius) => _squared = radius * radius;
        internal readonly bool Jammed(Vector2 point) =>
            (Time > 0 && point.DistanceSquaredTo(Center) <= _squared) ||
            (PreviousTime > 0 && point.DistanceSquaredTo(Previous) <= _squared);

        internal void Drop(Vector2 center, bool retain, double duration, Vector2 viewer)
        {
            PreviousTime = retain && Time > 0 ? Time : 0;
            if (PreviousTime > 0) Previous = Center;
            Center = center;
            Time = duration;
            Inside = Jammed(viewer);
        }

        internal bool Advance(double delta, Vector2 viewer)
        {
            if (Time <= 0) return false;
            bool previous = PreviousTime > 0;
            Time = Math.Max(0, Time - delta);
            PreviousTime = Math.Max(0, PreviousTime - delta);
            bool wasInside = Inside;
            Inside = Jammed(viewer);
            return Inside != wasInside || Time == 0 || previous && PreviousTime == 0;
        }

        private readonly bool Intersects(Vector2 center, Vector2 start, Vector2 end)
        {
            var line = end - start;
            float squared = line.LengthSquared();
            float t = squared < 1e-20f ? 0 : (center - start).Dot(line) / squared;
            var nearest = t <= 0 ? start : t >= 1 ? end : start + line * t;
            return center.DistanceSquaredTo(nearest) <= _squared;
        }

        internal readonly bool Crosses(Vector2 start, Vector2 end) =>
            Time > 0 && Intersects(Center, start, end) || PreviousTime > 0 && Intersects(Previous, start, end);
    }

    internal readonly record struct Wave(double Radius, double Damage, int Travel, int Exposure, double Period)
    {
        internal int Last(double age) => Math.Min(Travel + Exposure - 1, (int)Math.Floor((age + 0.000001) / Period));

        internal double Pulse(double distance, int tick, int count)
        {
            double fraction = distance / Radius;
            if (fraction > 1 || count >= Exposure) return 0;
            int arrival = (int)Math.Ceiling(fraction * Travel);
            if (tick < arrival || tick >= arrival + Exposure) return 0;
            return Damage * (1 - 0.25 * fraction) / Exposure;
        }
    }

    internal static double Intersect(Vector2 start, Vector2 direction, Vector2 center, double radius)
    {
        Vector2 offset = center - start;
        double along = offset.Dot(direction);
        double disc = radius * radius - offset.LengthSquared() + along * along;
        if (disc < 0) return double.PositiveInfinity;
        double half = Math.Sqrt(disc);
        return along + half >= 0 ? Math.Max(0, along - half) : double.PositiveInfinity;
    }

    internal enum CargoEvent { None, Detonate, Drop, Return, Arm, Place, Armed }
    internal struct CarryClock
    {
        internal string Action;
        internal bool Pressed, RemoteTimed, Stunned, Planting;
        internal int Epoch;
        internal double HeldUntil, Hold, LocalHold, Fuse, Progress, Grip, Impact;

        internal static CarryClock Initial => new() { Action = "", HeldUntil = -1, LocalHold = -1, Fuse = -1 };

        internal void Release()
        {
            HeldUntil = LocalHold = -1;
            RemoteTimed = Pressed = false;
            Action = "";
            Hold = Grip = 0;
        }

        internal void Pickup()
        {
            ++Epoch;
            Stunned = Planting = false;
        }

        internal void SetDown(bool activate)
        {
            Action = "place";
            Planting = activate;
            Progress = Hold = 0;
        }

        internal void Predict(double delta, bool valid, double duration)
        {
            if (!valid || Action != "") LocalHold = -1;
            else if (LocalHold < duration)
            {
                LocalHold = Pressed ? Math.Min(duration, Math.Max(0, LocalHold) + delta) : 0;
                if (LocalHold >= duration - 0.00001) LocalHold = duration;
            }
            Pressed = false;
        }

        internal bool Confirm(int milliseconds, double now, double duration)
        {
            RemoteTimed = true;
            Hold = Math.Clamp(milliseconds * 0.001, 0, duration);
            HeldUntil = now + 1;
            return Hold >= duration;
        }

        internal CargoEvent Step(double delta, double now, bool carried, bool valid, bool stunned,
            bool freight, double duration, double placeTime, double countdown)
        {
            Impact = Math.Max(0, Impact - delta);
            if (Fuse >= 0 && (Fuse -= delta) <= 0) return CargoEvent.Detonate;
            if (!carried) return CargoEvent.None;
            if (!valid) return CargoEvent.Drop;
            if (stunned)
            {
                if (!Stunned) ++Epoch;
                if (Action == "pickup") return CargoEvent.Return;
                Action = "";
                HeldUntil = -1;
                Hold = 0;
                Pressed = false;
            }
            Stunned = stunned;
            if (Action == "" && !freight)
            {
                if (RemoteTimed)
                {
                    // A lost release can clear progress but never authorize a launch.
                    if (HeldUntil <= now) Hold = 0;
                }
                else Hold = Pressed || HeldUntil > now ? Hold + delta : 0;
                if (Hold >= duration - 0.00001) return CargoEvent.Arm;
            }
            else if (Action != "")
            {
                Progress = Math.Min(1, Progress + delta / placeTime);
                if (Progress >= 0.99999)
                {
                    if (Action == "place")
                    {
                        if (!Planting) return CargoEvent.Place;
                        Fuse = countdown;
                        return CargoEvent.Armed;
                    }
                    Action = "";
                }
            }
            return CargoEvent.None;
        }

        internal void GripPose()
        {
            var t = Mathf.SmoothStep(0.12, 0.88, Progress);
            Grip = Action == "pickup" ? t : Action == "place" ? 1 - t : 1;
        }

        internal void Present(double delta, double placeTime, bool carried)
        {
            Impact = Math.Max(0, Impact - delta);
            if (Fuse > 0) Fuse = Math.Max(0, Fuse - delta);
            if (!carried || Action == "") return;
            Progress = Math.Min(1, Progress + delta / placeTime);
            GripPose();
        }
    }
}
