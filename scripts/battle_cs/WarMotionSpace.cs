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
    private const int Cell = 128;
    private const float Margin = 2;
    private int _columns, _rows;
    private int[] _heads = [];
    private byte[] _terrain = [];
    private bool _hasTerrain;
    private int _width, _height;
    private float _tile, _largest;
    private bool _valid, _active;
    internal bool Collecting => _active;
    // Keep reference types out of the neighbour loop. The first half holds
    // physical poses from the sync point, the second holds committed poses.
    private struct Circle
    {
        public Vector2 Center;
        public float Radius;
        public int Next;
    }
    private struct Binding
    {
        public CharacterBody2D Node;
        public Rid Rid;
        public PhysicsDirectBodyState2D? Physics;
        public bool Committed;
    }
    private Binding[] _bodies = [];
    private Circle[] _circles = [];
    private int _count;
    private readonly Dictionary<Node2D, int> _byNode = new(ReferenceEqualityComparer.Instance);
    private long _typedReads, _fallbackReads, _commits, _maskReads;
    private long _gapRejects, _layerRejects, _foldedBounds;
    public long[] contact_counts() => [_gapRejects, _layerRejects, _foldedBounds];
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
        _largest = 0;
        _terrain = terrain;
        _hasTerrain = terrain.AsSpan().IndexOfAnyExcept((byte)0) >= 0;
        _width = width;
        _height = terrain.Length / width;
        _tile = tile;
        _columns = (int)Math.Ceiling(_width * tile / Cell);
        _rows = (int)Math.Ceiling(_height * tile / Cell);
        _heads = new int[_columns * _rows];
        _invalid = new ulong[_heads.Length];
        Array.Fill(_heads, -1);
        _cooldown = 0;
        _valid = true;
    }

    public void register_body(CharacterBody2D actor, CircleShape2D circle, WarMotorKernel motor)
    {
        JoinProofs();
        if (!_valid) return;
        int id = _count++;
        if (_count > _bodies.Length)
        {
            int capacity = Math.Max(32, _bodies.Length * 2);
            Array.Resize(ref _bodies, capacity);
            Array.Resize(ref _circles, capacity * 2);
            Array.Resize(ref _motion, capacity);
            Array.Resize(ref _proof, capacity);
        }
        _bodies[id] = new Binding { Node = actor, Rid = actor.GetRid() };
        _byNode[actor] = id;
        _motion[id] = default;
        float radius = circle.Radius; // shape changes invalidate all bindings
        _circles[id] = new Circle { Radius = radius };
        _largest = Math.Max(_largest, radius);
        motor.BindSpace(this, id);
    }

    public void invalidate()
    {
        JoinProofs();
        _valid = _active = false;
        Array.Clear(_bodies, 0, _count);
        _byNode.Clear();
        _count = 0;
    }

    public void begin_step() => BeginRoster(null);
    public void begin_roster(WarBattleGrid grid) => BeginRoster(grid);

    internal void BeginRoster(WarBattleGrid? grid)
    {
        JoinProofs();
        _active = false;
        long started = Costs?.Start() ?? 0;
        if (!_valid || _count == 0 || !Engine.IsInPhysicsFrame()) return;
        if (_cooldown > 0) { _cooldown--; return; }
        _active = true;
        _startSweeps = _sweeps;
        _startDirect = _direct;
        _delta = (float)_bodies[0].Node.GetPhysicsProcessDeltaTime();
        Array.Fill(_heads, -1);
        _frame = Engine.GetPhysicsFrames();
        ++_generation;
        // Kinematic transforms can lag scene positions during a fixed tick.
        // Read the physics server, not interpolated sprites. A direct state is
        // owned by its RID and only read here during synchronous physics.
        for (int i = 0; i < _count; i++)
        {
            ref var body = ref _bodies[i];
            body.Committed = false;
            ref var motion = ref _motion[i];
            // A floating body never moves autonomously. A completed fixed step
            // plus the next decision snapshot can confirm the synchronized pose.
            // Replacements, corrections and skipped frames use the server pose.
            bool aligned = grid != null && i < grid.Units.Length && ReferenceEquals(grid.Units[i], body.Node);
            bool reuse = aligned && motion.Finished && motion.Frame + 1 == _frame &&
                         grid!.HasDecisionPosition(i) && motion.End == grid.DecisionPositions[i];
            motion.Finished = false;
            motion.Travel = Math.Clamp(motion.Velocity.Length() * _delta + 1f, 1f, MaxTravel);
            if (reuse && !_audit)
            {
                Index(i, motion.End);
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
            Index(i, center);
        }
        if (Costs != null) started = Costs.Record(ref Costs.Snapshot, started);
        PrepareSweeps();
        if (Costs != null) Costs.Record(ref Costs.Sweeps, started);
    }

    private static Vector2 ReadServer(Rid rid)
    {
        using var state = PhysicsServer2D.BodyGetState(rid, PhysicsServer2D.BodyState.Transform);
        return state.AsTransform2D().Origin;
    }

    private void Index(int index, Vector2 center)
    {
        int x = Math.Clamp((int)(center.X / Cell), 0, _columns - 1);
        int y = Math.Clamp((int)(center.Y / Cell), 0, _rows - 1);
        int cell = y * _columns + x;
        _circles[index].Center = center;
        _circles[index].Next = _heads[cell];
        _heads[cell] = index;
    }

    // A newly arrived body must block later movers even if its server-side
    // transform still names the old position. Keep BOTH locations until the
    // next sync. A teleport no longer cancels sweeping the entire battlefield.
    internal void Committed(int id, Node2D node, Vector2 position)
    {
        if (_proofPending != null) JoinProofs();
        if (!_active) return;
        if ((uint)id >= (uint)_count || !ReferenceEquals(node, _bodies[id].Node))
        {
            if (!_byNode.TryGetValue(node, out id)) { _active = false; return; }
        }
        ref var motion = ref _motion[id];
        if (_bodies[id].Committed)
        {
            if (motion.End == position) return;
            // An extra sector correction replaces the landing, while the
            // original sync pose stays indexed for the rest of the turn.
            if (motion.End != _circles[id].Center) RemoveLanding(id + _count, motion.End);
        }
        _bodies[id].Committed = true;
        motion.End = position;
        motion.Finished = true;
        motion.Frame = _frame;
        if (position == _circles[id].Center) return;
        if (_planned && position.DistanceSquaredTo(_circles[id].Center) > motion.Travel * motion.Travel)
            InvalidateArrival(position, _circles[id].Radius);
        int index = id + _count;
        _circles[index].Radius = _circles[id].Radius;
        Index(index, position);
        _commits++;
    }

    private void RemoveLanding(int index, Vector2 center)
    {
        int x = Math.Clamp((int)(center.X / Cell), 0, _columns - 1);
        int y = Math.Clamp((int)(center.Y / Cell), 0, _rows - 1);
        ref var link = ref _heads[y * _columns + x];
        while (link >= 0 && link != index) link = ref _circles[link].Next;
        if (link == index) link = _circles[index].Next;
    }

    public void end_step()
    {
        JoinProofs();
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

    private bool TerrainOverlap(float left, float right, float top, float bottom, float radius)
    {
        int x0 = (int)(left / _tile), x1 = (int)(right / _tile);
        int y0 = (int)(top / _tile), y1 = (int)(bottom / _tile);
        for (int y = y0; y <= y1; y++)
            for (int x = x0; x <= x1; x++)
            {
                if (_terrain[y * _width + x] == 0) continue;
                // Cell corners outside even the rounded box around the
                // motion cannot touch the actual swept disc.
                float dx = Math.Max(0, Math.Max(left + radius - (x + 1) * _tile, x * _tile - (right - radius)));
                float dy = Math.Max(0, Math.Max(top + radius - (y + 1) * _tile, y * _tile - (bottom - radius)));
                if (dx * dx + dy * dy <= radius * radius) return true;
            }
        return false;
    }

    private bool NearCircle(int id, CharacterBody2D actor, Vector2 start, Vector2 end,
        float left, float right, float top, float bottom, float radius, uint? mask)
    {
        int x0 = Math.Max(0, (int)((left - _largest) / Cell));
        int x1 = Math.Min(_columns - 1, (int)((right + _largest) / Cell));
        int y0 = Math.Max(0, (int)((top - _largest) / Cell));
        int y1 = Math.Min(_rows - 1, (int)((bottom + _largest) / Cell));
        Vector2 motion = end - start;
        float lengthSquared = motion.LengthSquared();
        float margin = -1;
        for (int y = y0; y <= y1; y++)
        for (int x = x0; x <= x1; x++)
        {
            for (int i = _heads[y * _columns + x]; i >= 0; i = _circles[i].Next)
            {
                if (i == id || i == id + _count) continue;
                ref readonly var other = ref _circles[i];
                Vector2 p = other.Center;
                float r = other.Radius;
                if (p.X + r < left || p.X - r > right ||
                    p.Y + r < top || p.Y - r > bottom) continue;
                // Exact capsule against a circle with a conservative margin.
                // Stationary overlaps must still reach the engine's recovery.
                Vector2 offset = p - start;
                float t = lengthSquared == 0 ? 0 : Math.Clamp(offset.Dot(motion) / lengthSquared, 0, 1);
                float distance = (offset - motion * t).LengthSquared();
                if (distance > (radius + r) * (radius + r)) continue;

                // The broad margin also covers terrain rasterization. For
                // circle pairs, use the mover's live recovery margin plus a
                // rounding cushion. No touching pair is integrated here.
                float contact = _circles[id].Radius + r;
                if (distance > contact * contact)
                {
                    if (margin < 0) margin = actor.SafeMargin + 0.125f;
                    float reach = contact + margin;
                    if (distance > reach * reach)
                    {
                        ++_gapRejects;
                        continue;
                    }
                }
                if (!mask.HasValue)
                {
                    mask = actor.CollisionMask;
                    ++_maskReads;
                    if (mask.Value == 0) return false;
                }
                // Flight/landing and deployment can change both ends of
                // this pair inside a tick. Never cache layer bits per frame.
                int owner = i < _count ? i : i - _count;
                if ((mask.Value & _bodies[owner].Node.CollisionLayer) != 0) return true;
                ++_layerRejects;
            }
        }
        return false;
    }

    public long[] batch_counts() => [_typedReads, _fallbackReads, _commits, _maskReads];

    internal float PhysicalStep => _delta;

    internal bool TryStep(int id, CharacterBody2D actor, Vector2 start, Vector2 end)
    {
        if (_proofPending != null) JoinProofs();
        if (!_active || (uint)id >= (uint)_count || !ReferenceEquals(actor, _bodies[id].Node)) return false;
        _sweeps++;
        if (start != _circles[id].Center) return false;
        ref var motion = ref _motion[id];
        if (_planned)
        {
            if (_proof[id] == Sweep.Clear && (end - start).LengthSquared() <= motion.Travel * motion.Travel &&
                _invalid[motion.Cell] != _generation)
            {
                _accepted++;
                return true;
            }
        }
        float radius = _circles[id].Radius + Margin;
        float left = Math.Min(start.X, end.X) - radius, right = Math.Max(start.X, end.X) + radius;
        float top = Math.Min(start.Y, end.Y) - radius, bottom = Math.Max(start.Y, end.Y) + radius;
        if (!(left >= 0 && top >= 0 && right < _width * _tile && bottom < _height * _tile))
            return false;
        // Query the live mask only if something is actually close. Flight,
        // boarding and deployment can all change it inside a roster step.
        uint? mask = null;
        if (_hasTerrain && TerrainOverlap(left, right, top, bottom, radius))
        {
            mask = actor.CollisionMask;
            _maskReads++;
            if ((mask.Value & 1) != 0) return false;
        }
        return mask == 0 || !NearCircle(id, actor, start, end, left, right, top, bottom, radius, mask);
    }

    // Shared movement columns receive the result first. Publish only changes
    // to the scene, synchronously: later weapons and contacts observe them.
    // Committed() updates this row once more after sector/height correction.
    internal void PublishClear(int id, CharacterBody2D actor, Vector2 start, Vector2 initial,
        Vector2 velocity, Vector2 bounds, ref Vector2 end)
    {
        _direct++;
        ref var motion = ref _motion[id];
        motion.Velocity = velocity;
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
