using Godot;
using System;
using System.Collections.Generic;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarBattleGrid
{
    // Jobs in a decision round do not mutate other seats. Resolve before
    // emitting any commands so reloads and command effects retain roster order.
    private sealed class PlanningRound
    {
        internal readonly List<Engagement> Rows = new(32);
        internal readonly Action Work;
        internal PlanningRound() => Work = Run;
        private void Run()
        {
            foreach (var row in Rows) row.Plan();
        }
    }
    private readonly PlanningRound _plans = new();
    internal void Request(Engagement request) => _plans.Rows.Add(request);
    public long engagements_planned { get; private set; }
    public void resolve_plans()
    {
        if (_plans.Rows.Count == 0) return;
        try
        {
            Worker.Run(_plans.Work);
            engagements_planned += _plans.Rows.Count;
        }
        finally { _plans.Rows.Clear(); }
    }
}

public partial class WarWeaponController
{
    private readonly Engagement _engagement = new();
    private string[] _turretBones = [];
    private static readonly StringName MuzzlePosition = "muzzle_position";

    public void ai_loadout(int[] primary, double sniperLead, double sniperError, double ordinaryError)
    {
        var row = _engagement;
        row.Main = primary;
        row.Guns = new Engagement.Mount[_slots.Length];
        row.Live = new Engagement.Availability[_slots.Length];
        row.SniperLead = sniperLead;
        row.SniperError = sniperError;
        row.OrdinaryError = ordinaryError;
        _turretBones = new string[_slots.Length];
    }

    public void ai_mount(int index, double rate, double range, bool sniper, double speed, bool ground,
        double meleeReach, double minimum, double lead, double gravity, double blast, double safety,
        double counter, double switching, double lockTime, string bone, bool auto)
    {
        var slot = _slots[index];
        _turretBones[index] = bone;
        _engagement.Guns[index] = new()
        {
            Rate = rate, Range = range, Sniper = sniper, Speed = speed, GroundOnly = ground,
            MeleeReach = meleeReach, Mortar = minimum >= 0, Minimum = minimum, MortarLead = lead,
            Bomb = gravity > 0, BombGravity = gravity, Blast = blast, Safety = safety,
            Counter = counter >= 0, CounterRange = counter, SwitchTime = switching, Lock = lockTime,
            Charge = slot.Charge, Auto = auto, Ranged = slot.Ranged, Fed = slot.Capacity > 0
        };
    }

    private void CaptureTrigger()
    {
        var row = _engagement;
        row.Held = primary_held;
        row.HeldSub = secondary_held;
        row.Charging = charge;
        row.ChargingSub = secondary_charge;
    }

    public bool ai_trigger(int i, double distance, bool secondary, bool ready, double progress)
    {
        if (IsDashSlot(i)) return false;
        CaptureTrigger();
        ref var live = ref _engagement.Live[i];
        live.Ready = ready;
        live.LockedOn = progress >= 1;
        return _engagement.Trigger(i, distance, secondary);
    }

    // Snapshot all transient inputs before the worker sees the order. Stock
    // includes live loadout damage and ammunition edits from the session.
    public void request_plan(WarBattleGrid grid, WarUnitState target, byte[] stock,
        GDictionary turret, GArray lockProgress, Vector2 goal, int personality, double now,
        double until, bool retreat, bool visible, bool reacted, bool direct, bool pathBlocked,
        bool airborne, bool meleeAllowed, double forward, double cruise, double drag,
        Vector2 mapSize, double distance)
    {
        var row = _engagement;
        row.Position = _state.Body.Position;
        row.Velocity = _state.Body.Velocity;
        row.Target = target.Body.Position;
        row.EnemyVelocity = target.Body.Velocity;
        row.Distance = distance;
        row.Goal = goal;
        row.Height = _state.elevation;
        row.EnemyHeight = target.elevation;
        row.Space = _state.in_space;
        row.Vehicle = _state.Motor.Vehicle;
        row.Id = _state.actor_id;
        row.Now = now;
        row.Personality = personality;
        row.Current = _state.slot;
        row.SecondarySlot = _state.secondary_slot;
        row.MeleeContact = meleeAllowed;
        row.EnemySwing = target.Weapons.combo >= 0 && target.Weapons.DashSpeed == 0;
        row.Swinging = combo >= 0;
        row.Airborne = airborne;
        row.Firing = _state.order_fire;
        row.Attacking = attacking;
        row.Switching = switch_remaining > 0;
        row.Locked = double.IsFinite(stream_heading) || blocked(special_stage.Count != 0 || _state.clash.Count != 0, HasJobs);
        row.Channeling = Channeling;
        row.WeaponUntil = until;
        row.Retreat = retreat;
        row.Visible = visible;
        row.Reacted = reacted;
        row.Direct = direct;
        row.PathBlocked = pathBlocked;
        row.Cruise = cruise;
        row.Drag = drag;
        row.ForwardSpeed = forward;
        CaptureTrigger();
        bool rotating = turret.Count != 0;
        var heading = Vector2.FromAngle((float)_state.facing);
        Array.Clear(row.Live);
        foreach (int i in _enabled)
        {
            if (IsDashSlot(i)) continue;
            ref var live = ref row.Live[i];
            ref readonly var gun = ref row.Guns[i];
            live.Ready = (stock[i] & 1) != 0;
            live.Stock = (stock[i] & 2) != 0;
            live.Heading = rotating && turret.TryGetValue(_turretBones[i], out var offset)
                ? Vector2.FromAngle((float)(_state.facing + offset.AsDouble())) : heading;
            if (gun.Lock > 0) live.LockedOn = lockProgress[i].AsDouble() >= 1;
            if (!gun.Mortar && !gun.Bomb) continue;
            live.Cooled = ReadyAt(i) <= 0;
            if (gun.Bomb) live.Muzzle = _state.Display.Call(MuzzlePosition, i).AsVector2();
            var point = row.BlastPoint(i);
            live.Safe = point.X >= 0 && point.Y >= 0 && point.X <= mapSize.X && point.Y <= mapSize.Y &&
                (gun.Bomb || row.Position.DistanceSquaredTo(point) <= gun.Range * gun.Range) &&
                !grid.ally_in_blast(point, gun.Safety, _state.team);
        }
        grid.Request(row);
    }

    internal bool NeedsBreach => _engagement.Result.Breach;
    internal Engagement.Order ConsumePlan(GDictionary memory, out double distance)
    {
        var row = _engagement;
        ref readonly var result = ref row.Result;
        if (result.WeaponUntil > 0) memory[BattleKey.WeaponUntil] = result.WeaponUntil;
        if (!row.Retreat && result.Clear && (row.Space || !row.Guns[result.Slot].Ranged))
            memory[BattleKey.Braking] = result.Braking;
        distance = row.Distance;
        return result;
    }

    public GDictionary planned_order(GDictionary memory)
    {
        var result = ConsumePlan(memory, out var distance);
        return new()
        {
            [BattleKey.Slot] = result.Slot, [BattleKey.Distance] = distance, [BattleKey.Aim] = result.Aim,
            [BattleKey.Move] = result.Move, [BattleKey.Target] = result.Target, [BattleKey.Destination] = result.Destination,
            [BattleKey.Clear] = result.Clear, [BattleKey.Fire] = result.Fire, [BattleKey.Secondary] = result.Secondary,
            [BattleKey.Scoped] = result.Scoped, [BattleKey.Guard] = result.Guard, [BattleKey.Perceived] = result.Perceived,
            [BattleKey.ArtillerySlot] = result.Artillery, [BattleKey.Breach] = result.Breach
        };
    }

    private GDictionary EmptyPlan(Vector2 destination) => new()
    {
        [BattleKey.Aim] = Vector2.FromAngle((float)_state.facing), [BattleKey.Move] = Vector2.Zero,
        [BattleKey.Fire] = false, [BattleKey.Secondary] = false, [BattleKey.Guard] = false, [BattleKey.Slot] = _state.slot,
        [BattleKey.Clear] = false, [BattleKey.Distance] = double.PositiveInfinity, [BattleKey.Destination] = destination,
        [BattleKey.Scoped] = false, [BattleKey.ArtillerySlot] = -1, [BattleKey.Target] = destination, [BattleKey.Perceived] = false
    };

    public GDictionary route_plan(Node scene, GDictionary memory, Node2D? target, Vector2 destination, GDictionary hit)
    {
        if (target == null) return EmptyPlan(destination);
        var order = planned_order(memory);
        if (!_engagement.Result.Breach) return order;
        var site = EmptyPlan(destination);
        site[BattleKey.Slot] = _engagement.Result.Slot;
        site[BattleKey.Perceived] = _engagement.Result.Perceived;
        site[BattleKey.Distance] = _engagement.Distance;
        scene.Call("_resolve_structure", _state.Body, memory, site, target.Position, false, hit, Vector2.Zero);
        return site[BattleKey.Clear].AsBool() ? site : order;
    }
}
