using Godot;
using static ProjectWar.Battle.StrategicRules;

namespace ProjectWar.Battle;

// A replica updates this same clock, but only extrapolates the pose and fuse.
public partial class WarDeviceClock : RefCounted
{
    private CarryClock _clock = CarryClock.Initial;
    public string action { get => _clock.Action; set => _clock.Action = value; }
    public bool pressed { get => _clock.Pressed; set => _clock.Pressed = value; }
    public bool remote_timed { get => _clock.RemoteTimed; set => _clock.RemoteTimed = value; }
    public bool stunned { get => _clock.Stunned; set => _clock.Stunned = value; }
    public bool planting { get => _clock.Planting; set => _clock.Planting = value; }
    public int arm_epoch { get => _clock.Epoch; set => _clock.Epoch = value; }
    public double hold { get => _clock.Hold; set => _clock.Hold = value; }
    public double held_until { get => _clock.HeldUntil; set => _clock.HeldUntil = value; }
    public double local_hold { get => _clock.LocalHold; set => _clock.LocalHold = value; }
    public double fuse { get => _clock.Fuse; set => _clock.Fuse = value; }
    public double progress { get => _clock.Progress; set => _clock.Progress = value; }
    public double grip { get => _clock.Grip; set => _clock.Grip = value; }
    public double impact { get => _clock.Impact; set => _clock.Impact = value; }
    public void release() => _clock.Release();
    public void pickup() => _clock.Pickup();
    public void place(bool activate) => _clock.SetDown(activate);
    public void predict(double delta, bool valid, double duration) => _clock.Predict(delta, valid, duration);
    public bool confirm(int milliseconds, double now, double duration) => _clock.Confirm(milliseconds, now, duration);
    public int step(double delta, double now, bool carried, bool valid, bool stagger,
        bool freight, double duration, double placeTime, double countdown) =>
        (int)_clock.Step(delta, now, carried, valid, stagger, freight, duration, placeTime, countdown);

    public void pose() => _clock.GripPose();
    public void present(double delta, double placeTime, bool carried) => _clock.Present(delta, placeTime, carried);
}
