using Godot;
using System;
using System.Collections.Generic;

namespace ProjectWar.Battle;

/// <summary>
/// Conservative, battle-local broad phase for floating bodies. It can prove a
/// sweep empty. Any possible overlap (including a stationary one) is still
/// resolved by CharacterBody2D in the original sequential actor order.
/// </summary>
public partial class WarMotionSpace : RefCounted
{
    private bool _valid, _active;
    internal bool Collecting => _active;
    private struct Binding
    {
        public CharacterBody2D Node;
        public Rid Rid;
        public PhysicsDirectBodyState2D? Physics;
    }
    private Binding[] _bodies = [];
    private readonly ContactField _field = new();
    private BattleThread? _worker;
    // A teleport or an isolated preview can precede the first batch.
    private void EnsureIndex()
    {
        if (!_field.Pending) return;
        if (_worker == null) _field.Prepare();
        else _worker.Run(_field.PrepareIndex);
    }
    private int _count;
    private readonly Dictionary<Node2D, int> _byNode = new(ReferenceEqualityComparer.Instance);
    private long _typedReads, _fallbackReads;
    private long _foldedBounds;
    public long[] contact_counts() => [_field.GapRejects, _field.LayerRejects, _foldedBounds];
    private long _sweeps, _direct, _differences;
    private long _startSweeps, _startDirect;
    private int _cooldown;
    private float _delta;
    private readonly bool _audit = Array.IndexOf(OS.GetCmdlineUserArgs(), "--verify-motion") >= 0;

    public void configure(byte[] terrain, int width, float tile)
    {
        invalidate();
        if (width <= 0 || !float.IsFinite(tile) || tile <= 0 || terrain.Length == 0 ||
            terrain.Length % width != 0) return;
        _field.Configure(terrain, width, tile);
        _cooldown = 0;
        _valid = true;
    }

    public void register_body(CharacterBody2D actor, CircleShape2D circle, WarMotorKernel motor)
    {
        if (!_valid) return;
        EnsureIndex();
        int id = _count++;
        if (_count > _bodies.Length)
        {
            int capacity = Math.Max(32, _bodies.Length * 2);
            Array.Resize(ref _bodies, capacity);
        }
        _bodies[id] = new Binding { Node = actor, Rid = actor.GetRid() };
        _byNode[actor] = id;
        _field.Register(id, _bodies.Length, circle.Radius);
        motor.BindSpace(this, id);
    }

    public void invalidate()
    {
        _field.Pending = false;
        _worker = null;
        _valid = _active = false;
        Array.Clear(_bodies, 0, _count);
        _byNode.Clear();
        _count = 0;
    }

    public void begin_step() => BeginRoster(null);
    public void begin_roster(WarBattleGrid grid) => BeginRoster(grid);

    internal void BeginRoster(WarBattleGrid? grid)
    {
        _field.Pending = false;
        _worker = grid?.Worker;
        _active = false;
        long started = Costs?.Start() ?? 0;
        if (!_valid || _count == 0 || !Engine.IsInPhysicsFrame()) return;
        if (_cooldown > 0) { _cooldown--; return; }
        _active = true;
        _startSweeps = _sweeps;
        _startDirect = _direct;
        _delta = (float)_bodies[0].Node.GetPhysicsProcessDeltaTime();
        ulong frame = Engine.GetPhysicsFrames();
        // Kinematic transforms can lag scene positions during a fixed tick.
        // Read the physics server, not interpolated sprites. A direct state is
        // owned by its RID and only read here during synchronous physics.
        for (int i = 0; i < _count; i++)
        {
            ref var body = ref _bodies[i];
            ref var motion = ref _field.Poses[i];
            // A floating body never moves autonomously. A completed fixed step
            // plus the next decision snapshot can confirm the synchronized pose.
            // Replacements, corrections and skipped frames use the server pose.
            bool aligned = grid != null && i < grid.Units.Length && ReferenceEquals(grid.Units[i], body.Node);
            bool reuse = aligned && motion.Finished && motion.Frame + 1 == frame &&
                         grid!.HasDecisionPosition(i) && motion.End == grid.DecisionPositions[i];
            motion.Finished = false;
            if (reuse && !_audit)
            {
                _field.Capture(i, motion.End);
                _reused++;
                continue;
            }
            if (body.Physics == null || !IsInstanceValid(body.Physics))
                body.Physics = PhysicsServer2D.BodyGetDirectState(body.Rid);
            Vector2 center;
            if (body.Physics != null)
            {
                center = body.Physics.Transform.Origin;
                _typedReads++;
            }
            else
            {
                center = ReadServer(body.Rid);
                _fallbackReads++;
            }
            if (_audit && body.Physics != null && center != ReadServer(body.Rid))
            {
                if (++_differences <= 4) GD.PushError($"Motion snapshot disagrees with the physics server for slot {i}");
                _active = false;
                return;
            }
            if (reuse)
            {
                if (motion.End == center) _confirmed++;
                else if (++_differences <= 4)
                    GD.PushError($"Motion sync disagrees for slot {i}: {motion.End}, server {center}");
            }
            _field.Capture(i, center);
        }
        if (Costs != null) started = Costs.Record(ref Costs.Snapshot, started);
        _field.Seal(_count, frame, _delta);
        if (Costs != null) Costs.Record(ref Costs.Sweeps, started);
    }

    private static Vector2 ReadServer(Rid rid)
    {
        using var state = PhysicsServer2D.BodyGetState(rid, PhysicsServer2D.BodyState.Transform);
        return state.AsTransform2D().Origin;
    }

    internal void Committed(int id, Node2D node, Vector2 position)
    {
        if (!_active) return;
        if ((uint)id >= (uint)_count || !ReferenceEquals(node, _bodies[id].Node))
        {
            if (!_byNode.TryGetValue(node, out id)) { _active = false; return; }
        }
        EnsureIndex();
        _field.Commit(id, position);
    }

    public void end_step()
    {
        _predicted = false;
        _field.Pending = false;
        _worker = null;
        Costs?.Report(this);
        // In a packed melee the narrow phase handles most moves anyway.
        // Retry periodically when the crowd begins to disperse.
        // A congested front line must not switch off the open-field shortcut
        // for a whole army. Keep the previous cutoff in ordinary small rooms.
        if (_active && !_audit)
        {
            long clear = _direct - _startDirect, total = _sweeps - _startSweeps;
            if (total >= 64)
            {
                if (clear * 4 < total) _cooldown = 8;
            }
            else if (clear * 4 < total * 3) _cooldown = 30;
        }
        _active = false;
    }
    public long[] counts() => [_sweeps, _direct, _differences];

    public long[] batch_counts() => [_typedReads, _fallbackReads, _field.Commits, _field.MaskReads];

    internal float PhysicalStep => _delta;

    internal bool TryStep(int id, CharacterBody2D actor, Vector2 start, Vector2 end)
    {
        if (!_active || (uint)id >= (uint)_count || !ReferenceEquals(actor, _bodies[id].Node)) return false;
        EnsureIndex();
        _sweeps++;
        return _field.Clear(id, start, end, new LiveLayers(actor, _bodies));
    }

    private readonly struct LiveLayers(CharacterBody2D actor, Binding[] bodies) : ContactField.ILayers
    {
        public float Margin => actor.SafeMargin;
        public uint Mask => actor.CollisionMask;
        public uint Layer(int owner) => bodies[owner].Node.CollisionLayer;
    }

    // Shared movement columns receive the result first. Publish only changes
    // to the scene, synchronously: later weapons and contacts observe them.
    // Committed() updates this row once more after sector/height correction.
    internal void PublishClear(int id, CharacterBody2D actor, Vector2 start, Vector2 initial,
        Vector2 velocity, Vector2 bounds, ref Vector2 end)
    {
        _direct++;
        _field.Poses[id].Velocity = velocity;
        if (initial != velocity) actor.Velocity = velocity;
        var prior = start;
        if (_audit)
        {
            bool hit = actor.MoveAndSlide();
            if (actor.Position != end || actor.Velocity != velocity || hit)
            {
                if (++_differences <= 4)
                    GD.PushError($"Motion mismatch frame {Engine.GetPhysicsFrames()} slot {id} at {start} -> {end}, engine {actor.Position}, hit {hit}");
            }
            prior = end = actor.Position;
        }
        // No callbacks or contacts occur between the clear result and
        // map bounds. Avoid notifying the visual subtree twice for actors
        // pushing against a boundary.
        var bounded = end.Clamp(new Vector2(32, 32), bounds);
        if (bounded != end) ++_foldedBounds;
        end = bounded;
        if (end != prior) actor.Position = end;
    }
}
