using Godot;
using System;

namespace ProjectWar.Battle;

/// <summary>Authoritative clip time advances at physics frequency. Sampling
/// bones is a separate, staggered operation. Preview and battle use this same
/// clock so that skipping a draw cannot delay a strike or change a muzzle.</summary>
public partial class WarRigClock : RefCounted
{
    public long advanced_at_tick { get; set; } = -1;
    public long last_submit_tick { get; set; } = -1;
    public long last_pose_window { get; set; } = -1;
    private int _lastStride, _lastSlot = -1;
    private string _lastState = "";
    internal long PaintedAt { get; private set; } = -1;
    private bool _lastShield, _lastGuard, _lastAttack, _grouped, _hadDamage;
    public bool attack_controls_visibility { get; set; }
    public bool work_pose { get; set; }
    public bool pose_valid { get; set; }
    public bool dead { get; set; }
    public bool shield_visible { get; set; } = true;
    // A kick owns the animation and leg art, but never equips a hand item.
    // Remember slot changes here even if no pose is sampled between them.
    private int _actionSlot;
    private int[] _handsFree = Array.Empty<int>();
    public int held_slot { get; private set; }
    public int weapon_slot
    {
        get => _actionSlot;
        set
        {
            if (_actionSlot == value) return;
            _actionSlot = value;
            if (value >= 0 && Array.IndexOf(_handsFree, value) < 0) held_slot = value;
        }
    }

    public void bind_hand_slots(int[] handsFree, int fallback)
    {
        _handsFree = handsFree;
        held_slot = _actionSlot >= 0 && Array.IndexOf(handsFree, _actionSlot) < 0 ? _actionSlot : fallback;
    }
    public bool moving { get; set; }
    public bool boosting { get; set; }
    public bool guarding { get; set; }
    public double clock { get; set; }
    public double strafe_weight { get; set; }
    public double idle_hold_until { get; set; }
    public double attack_time { get; set; }
    public double attack_rate { get; set; } = 1;
    public double wrist_until { get; set; } = -1;
    public string state_clip { get; set; } = "";
    public string attack_clip { get; private set; } = "";
    private Vector2 _aim = Vector2.Inf, _target = Vector2.Inf;
    private double _duration = 0.5, _crouchDuration = 0.5, _hold, _recovery, _idleDelay;
    private string _crouch = "";
    private bool _allowGroups;

    public void configure(double hold, double recovery, double idleDelay, string crouch, double crouchDuration, bool groups)
    {
        _hold = hold;
        _recovery = recovery;
        _idleDelay = idleDelay;
        _crouch = crouch;
        _crouchDuration = crouchDuration;
        _allowGroups = groups;
    }

    public void set_attack(string clip, double duration)
    {
        attack_clip = clip;
        _duration = duration;
    }

    public void reset_idle()
    {
        idle_hold_until = 0;
        _aim = _target = Vector2.Inf;
    }

    public void stop_wrist_fire()
    {
        if (wrist_until < 0) return;
        wrist_until = -1;
        if (attack_clip is "Common_Shoot_A_L" or "Common_Shoot_A_FA" or "Common_Shoot_A")
        {
            attack_clip = "";
            idle_hold_until = 0;
        }
        pose_valid = false;
    }

    internal void Motion(int pose)
    {
        if (pose < 0) return;
        boosting = (pose & 1) != 0;
        guarding = (pose & 2) != 0;
        moving = (pose & 4) != 0;
    }

    public bool held_attacking(WarUnitState? seat) =>
        (attack_clip.Length != 0 && clock >= wrist_until) ||
        (seat != null && (seat.order_scoped || seat.clash.Count != 0));

    public bool tackle_pose(WarUnitState? seat) =>
        attack_clip == "Common_Push_A" && seat?.Weapons is { combo: < 0 };

    public void advance(WarUnitState? seat, double delta, long tick, bool remote = false)
    {
        if (delta > 0) seat?.Weapons?.AdvanceSwingPose(delta, remote && seat.clash.Count == 0);
        if (seat != null && seat.clash.Count != 0) return;
        if (delta > 0) advanced_at_tick = tick;
        if (state_clip.Length != 0 && seat != null)
        {
            if (seat.stun_remaining <= 0 && state_clip is "Common_Daze" or "Common_Stagger" or "Common_Stun")
            {
                state_clip = "";
                idle_hold_until = 0;
                pose_valid = false;
            }
            if (state_clip == "Common_Guard_A_L" && seat.Weapons is { counter_stance: false })
            {
                state_clip = "";
                pose_valid = false;
            }
        }
        clock += delta;
        if (seat != null && !dead)
        {
            if (attack_clip.Length > 0 || seat.prevents_idle(_aim, _target, seat.tool_motion))
                idle_hold_until = clock + _idleDelay;
            _aim = seat.order_aim;
            _target = seat.order_target;
        }
        if (delta > 0 && seat != null)
        {
            double lean = 0;
            if (moving && (boosting || seat.Hover) && !dead && seat.stun_remaining <= 0 && seat.mount_info.Count == 0)
            {
                Vector2 v = seat.Body.Velocity;
                double side = v.Normalized().Dot(Vector2.FromAngle((float)seat.facing).Orthogonal());
                lean = Math.Sign(side) * Mathf.SmoothStep(0.46, 0.94, Math.Abs(side)) * Mathf.SmoothStep(2.0, 35, v.Length());
            }
            if (strafe_weight != lean) strafe_weight = Mathf.MoveToward(strafe_weight, lean, 7.5 * delta);
        }
        if (wrist_until >= 0 && clock >= wrist_until) stop_wrist_fire();
        if (attack_clip.Length == 0 || dead || state_clip.Length != 0) return;
        if (tackle_pose(seat))
        {
            if (seat!.tackle_remaining > 0) attack_time = Math.Min(_hold, attack_time + delta);
            else
            {
                attack_time = Math.Max(attack_time, _hold) + delta;
                if (attack_time >= _hold + _recovery)
                {
                    attack_clip = "";
                    idle_hold_until = clock + _idleDelay;
                }
            }
            return;
        }
        attack_time += delta * attack_rate;
        if ((attack_clip == "QuitPilot" || attack_clip == _crouch) && seat?.emergency_return_remaining >= 0)
            attack_time = Math.Min(attack_time, _crouchDuration);
        else if (seat?.Weapons is not { combo: >= 0 } && attack_time >= _duration)
        {
            if (attack_clip == "EnterPilot" && seat != null) seat.boarding = false;
            attack_clip = "";
        }
    }

    // The ordinary muzzle path samples this exact animation clock, not the
    // last submitted draw. Only accept poses without any custom overlays.
    // Keep flags in sync with SocketPose in gm_visual.gd.
    private const int Fire = 1, Walking = 2, Gliding = 4;
    // These clips replace the entire skeleton. Approval is deliberately
    // separate from pose sampling so a state change always rechecks layers.
    internal const int Swing = 8, Stagger = 16;
    public int action_pose(WarUnitState s)
    {
        if (dead || s.is_player || s.viewer_locked || s.carrying || work_pose || s.tool_motion >= 0 ||
            s.parked_by >= 0 || s.clash.Count != 0 || s.mount_info.Count != 0 || s.tackle_remaining > 0 ||
            s.evasion > 0 || s.active_system || s.order_scoped || guarding || wrist_until >= 0 ||
            s.Weapons is not { } w || w.artillery_slot >= 0 || s.slot < 0 || w.reload_time(s.slot) > 0) return 0;
        if (s.stun_remaining > 0 && attack_clip.Length == 0)
            return state_clip is "Common_Daze" or "Common_Stagger" or "Common_Stun" ? Stagger : 0;
        if (s.stun_remaining > 0 || state_clip.Length != 0 || attack_clip.Length == 0 || w.combo < 0 ||
            strafe_weight != 0 || !w.CanSampleSwing) return 0;
        return Swing;
    }

    public double action_clock(WarUnitState s, int kind)
    {
        pose_valid = false;
        MovingSample();
        if (kind == Stagger) return clock;
        return attack_time = s.Weapons.swing_time();
    }

    public long socket_samples { get; private set; }
    public int socket_pose(WarUnitState? seat, bool advanced)
    {
        if (seat == null || seat.is_player || seat.viewer_locked || dead || guarding ||
            state_clip.Length != 0 || seat.stun_remaining > 0 || seat.tackle_remaining > 0 ||
            seat.evasion > 0 || seat.active_system || seat.order_scoped || seat.parked_by >= 0 ||
            seat.carrying || seat.tool_motion >= 0 || work_pose || seat.clash.Count != 0 ||
            seat.mount_info.Count != 0 || seat.Weapons is not { } w || w.combo >= 0 ||
            w.artillery_slot >= 0 || w.charge_slot >= 0 || w.secondary_charge_slot >= 0 ||
            w.switch_remaining > 0 || wrist_until >= 0 || strafe_weight != 0 ||
            attack_clip is "Common_Push_A" or "EnterPilot" or "QuitPilot" || attack_clip == _crouch)
            return -1;

        bool attack = attack_clip.Length != 0;
        if (attack)
        {
            // Expiry can change clips and ownership. Let the complete pose
            // path handle that boundary. An ordinary muzzle probe advances no
            // time, but still suppresses idle and records this tick's aim.
            if (attack_time >= _duration) return -1;
            if (!advanced) advance(seat, 0, 0);
        }
        else if (double.IsFinite(w.stream_heading)) idle_hold_until = clock + _idleDelay;

        bool glide = boosting || seat.in_space || seat.elevation > 2 || seat.flying ||
            seat.Motor.boost_pose || moving && seat.Hover && !seat.submerged;
        pose_valid = false;
        if (!advanced) ++socket_samples;
        return (attack ? Fire : 0) | (moving ? Walking : 0) | (glide ? Gliding : 0);
    }

    private long _deferredAt = -1;
    private static readonly StringName Paint = "_commit_pose", Lights = "_sync_light_group",
        DamageChanged = "_damage_changed";

    public bool grouped => _grouped;
    public bool compact_blades { get; private set; }

    internal void SetBladeDetail(WarUnitState seat, bool compact)
    {
        if (compact == compact_blades) return;
        compact_blades = compact;
        // A streamed loop bypasses the sprite/material binding pass.
        seat.draw_rig?.InvalidateLoop();
        last_pose_window = -1;
    }

    internal bool FullRate => dead || state_clip.Length > 0;

    // Entry for tools or manual animation sampling outside the world scheduler.
    public bool submit(WarUnitState seat, long tick, long phase, int stride, bool group) =>
        SubmitRow(seat, tick, phase, stride, group, null, -1);

    internal bool SubmitRow(WarUnitState seat, long tick, long phase, int stride, bool group,
        WarUnitBatch? batch, int row, WarBattleSimulation? spare = null)
    {
        Node2D node = seat.Display;
        if (last_submit_tick == tick || !node.IsVisibleInTree()) return false;
        if (seat.viewer_locked || FullRate && (dead || stride <= 1 || !group)) stride = 1;
        else if (FullRate) stride = Math.Min(stride, state_clip is "Common_Daze" or "Common_Stagger" or "Common_Stun" ? 3 : 2);
        seat.draw_rig?.SetDistant(stride > 1);
        bool lights = _allowGroups && stride > 1 && group;
        if (lights != _grouped)
        {
            _grouped = lights;
            node.Call(Lights, lights);
        }
        bool damaged = seat.part_damage.Count != 0;
        if (_lastState != state_clip || _lastSlot != weapon_slot || _lastShield != shield_visible || _lastGuard != guarding ||
            damaged != _hadDamage || (damaged && node.Call(DamageChanged).AsBool()) ||
            (attack_controls_visibility && _lastAttack != held_attacking(seat)))
        {
            _lastAttack = held_attacking(seat);
            _lastState = state_clip;
            _lastSlot = weapon_slot;
            _lastShield = shield_visible;
            _lastGuard = guarding;
            _hadDamage = damaged;
            last_pose_window = -1;
        }
        if (stride > 1)
        {
            if (!seat.adaptive_poses || stride < 4) phase = tick;
            long window = (phase + seat.actor_id % stride) / stride;
            if (window == last_pose_window && stride == _lastStride)
            {
                last_submit_tick = tick;
                return false;
            }
            // Commit only when painted. The first reaction pose and all
            // visibility edges cleared the window above. Later samples of
            // the same distant stagger may use an interpolated frame too.
            // Never postpone a swing, guard, or two successive ticks.
            if (spare != null && last_pose_window >= 0 && stride == _lastStride &&
                (!FullRate || state_clip is "Common_Daze" or "Common_Stagger" or "Common_Stun") &&
                seat.Weapons.combo < 0 && !seat.guarding &&
                (!attack_controls_visibility || !_lastAttack) &&
                tick > _deferredAt + 1 && tick <= PaintedAt + stride && advanced_at_tick == tick)
            {
                _deferredAt = tick;
                spare.QueuePose(row);
                return false;
            }
            last_pose_window = window;
            _lastStride = stride;
        }
        else { last_pose_window = -1; _lastStride = 1; }
        bool advanced = advanced_at_tick == tick;
        var layers = seat.draw_rig;
        if (batch == null || !advanced || stride <= 1 || layers == null || !layers.StreamLoop(seat, this, batch, row))
        {
            layers?.InvalidateLoop();
            node.Call(Paint, advanced);
        }
        PaintedAt = last_submit_tick = tick;
        return true;
    }
}
