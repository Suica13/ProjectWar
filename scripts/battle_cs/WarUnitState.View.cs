using Godot;
using System;

namespace ProjectWar.Battle;

// Presentation only. Never change the simulation clock, targeting, firing or
// animation time when the camera moves or the number of visible rigs changes.
public partial class WarUnitState
{
    public double pose_interval { get; set; } = 1.0 / 30.0;
    public bool adaptive_poses { get; set; } = true;

    public int display_stride(Vector2 camera, Vector2 center, double zoom, int count,
        int hz, bool focused, bool distant, bool busy = false)
    {
        if (focused || is_player || pose_interval <= 0 || tackle_remaining > 0 ||
            evasion > 0 || carrying || tool_motion >= 0 || clash.Count != 0)
            return 1;

        Vector2 position = Body.Position;
        double distance = position.DistanceSquaredTo(camera);
        double screenDistance = position.DistanceSquaredTo(center) * zoom * zoom;
        bool lowPriority = busy && adaptive_poses && owner_peer == 0 &&
            (distant || screenDistance > 210 * 210);
        if (lowPriority && Weapons.combo >= 0) return Math.Max(1, hz / 20);
        // A remote swing needs a smoother arc than locomotion. Its clock,
        // contact samples and hit window always stay at the simulation rate.
        if (Weapons.combo >= 0)
            return adaptive_poses && count >= 80 && owner_peer == 0 &&
                (distant || zoom >= 0.7 && distance > 260 * 260)
                ? Math.Max(1, hz / 30) : 1;
        int radius = count >= 40 ? 260 : 500;
        if (zoom >= 0.7 && distance <= radius * radius) return 1;
        double interval = pose_interval;
        if (count >= 40 && distance > 850 * 850) interval = Math.Max(interval, 1.0 / 20);
        if (adaptive_poses && count >= 96 && zoom < 0.7 && distant &&
            screenDistance > 210 * 210)
            interval = Math.Max(interval, 1.0 / (count < 180 ? 10 : count < 400 ? 8 : 6));

        int stride = Math.Max(1, (int)Math.Round(interval * hz, MidpointRounding.AwayFromZero));
        if (!adaptive_poses || count < 48) return stride;
        int rate = count < 96 ? 20 : count < 180 ? 15 : count < 400 ? 12 : count < 800 ? 10 : 8;
        if (zoom >= 0.75 || distance * zoom * zoom < 210 * 210) rate = Math.Max(rate, 20);
        else if (zoom >= 0.5) rate = Math.Max(rate, 12);
        if (lowPriority) rate = Math.Min(rate, zoom < 0.55 ? 10 : 15);
        return Math.Max(stride, (int)Math.Round((double)hz / rate, MidpointRounding.AwayFromZero));
    }

    private static readonly StringName RefreshPlate = "_refresh_plate";
    private bool _plateDirty = true;
    private double _lastHealth = double.NegativeInfinity;
    private int _lastTeam = -1;
    private bool _friendly, _shielded, _debug, _unavailable;

    // Visibility edges from a local viewer (fog, lock, or altitude) are
    // events. Ordinary combat values are already in the roster's numeric rows.
    public void invalidate_plate() => _plateDirty = true;

    public void present_plate(int viewerTeam, bool debug)
    {
        bool friendly = is_player || team == viewerTeam;
        bool shielded = invulnerable > 0;
        bool unavailable = awaiting_deployment || exit_remaining > 0;
        bool healthChanged = hp != _lastHealth || team != _lastTeam;
        bool redraw = _plateDirty || shielded != _shielded || debug != _debug || (hp <= 0) != (_lastHealth <= 0);
        if (!redraw && !healthChanged && friendly == _friendly && unavailable == _unavailable) return;
        _lastHealth = hp;
        _lastTeam = team;
        _friendly = friendly;
        _shielded = shielded;
        _debug = debug;
        _unavailable = unavailable;
        _plateDirty = false;
        if (redraw) Body.QueueRedraw();
        Body.Call(RefreshPlate, healthChanged);
    }
}
