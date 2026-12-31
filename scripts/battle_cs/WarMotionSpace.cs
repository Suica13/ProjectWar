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
    private readonly bool _classic = Array.IndexOf(OS.GetCmdlineUserArgs(), "--classic-crowd") >= 0;
    private int _width, _height;
    private float _tile, _largest;
    private bool _valid, _active;
    private readonly List<Body> _bodies = [];
    private long _sweeps, _direct, _differences;
    private long _startSweeps, _startDirect;
    private int _cooldown;
    private float _delta;
    private readonly bool _audit = Array.IndexOf(OS.GetCmdlineUserArgs(), "--verify-motion") >= 0;

    private sealed class Body(CharacterBody2D node, CircleShape2D circle)
    {
        internal readonly CharacterBody2D Node = node;
        // The shape's Changed signal invalidates the entire binding.
        internal readonly float Radius = circle.Radius;
        internal Vector2 Center;
        internal readonly Rid Rid = node.GetRid();
        internal int Next;
    }

    public void configure(byte[] terrain, int width, float tile)
    {
        invalidate();
        if (width <= 0 || !float.IsFinite(tile) || tile <= 0 || terrain.Length == 0 ||
            terrain.Length % width != 0) return;
        _largest = 0;
        _terrain = terrain;
        _hasTerrain = _classic || terrain.AsSpan().IndexOfAnyExcept((byte)0) >= 0;
        _width = width;
        _height = terrain.Length / width;
        _tile = tile;
        _columns = (int)Math.Ceiling(_width * tile / Cell);
        _rows = (int)Math.Ceiling(_height * tile / Cell);
        _heads = new int[_columns * _rows];
        Array.Fill(_heads, -1);
        _cooldown = 0;
        _valid = true;
    }

    public void register_body(CharacterBody2D actor, CircleShape2D circle, WarMotorKernel? motor)
    {
        if (!_valid) return;
        int id = _bodies.Count;
        _bodies.Add(new Body(actor, circle));
        _largest = Math.Max(_largest, circle.Radius);
        motor?.BindSpace(this, id);
    }

    public void invalidate()
    {
        _valid = _active = false;
        _bodies.Clear();
    }

    public void begin_step()
    {
        _active = false;
        if (!_valid || _bodies.Count == 0 || !Engine.IsInPhysicsFrame()) return;
        if (_cooldown > 0) { _cooldown--; return; }
        _active = true;
        _startSweeps = _sweeps;
        _startDirect = _direct;
        _delta = (float)_bodies[0].Node.GetPhysicsProcessDeltaTime();
        Array.Fill(_heads, -1);
        // The physics server can hold the previous transform while a node
        // already has a new position. Read each collider once, before any
        // movement. In particular do not test against the next rider in a
        // queue using their already updated presentation transform.
        for (int i = 0; i < _bodies.Count; i++)
        {
            var b = _bodies[i];
            using var state = PhysicsServer2D.BodyGetState(b.Rid, PhysicsServer2D.BodyState.Transform);
            Vector2 p = state.AsTransform2D().Origin;
            if (p.DistanceSquaredTo(b.Center) > 32 * 32)
                _active = false; // teleport or spawn
            b.Center = p;
            int x = Math.Clamp((int)(p.X / Cell), 0, _columns - 1);
            int y = Math.Clamp((int)(p.Y / Cell), 0, _rows - 1);
            int index = y * _columns + x;
            b.Next = _heads[index];
            _heads[index] = i;
        }
    }

    public void end_step()
    {
        // In a packed melee the narrow phase handles most moves anyway.
        // Retry periodically when the crowd begins to disperse.
        // A congested front line must not switch off the open-field shortcut
        // for a whole army. Keep the previous cutoff in ordinary small rooms.
        if (_active && !_audit)
        {
            long clear = _direct - _startDirect, total = _sweeps - _startSweeps;
            if (!_classic && total >= 64)
            {
                if (clear * 4 < total) _cooldown = 8;
            }
            else if (clear * 4 < total * 3) _cooldown = 30;
        }
        _active = false;
    }
    public long[] counts() => [_sweeps, _direct, _differences];

    internal bool TryStep(int id, CharacterBody2D actor, Vector2 velocity, out Vector2 end)
    {
        end = default;
        if (!_active || (uint)id >= _bodies.Count || actor != _bodies[id].Node) return false;
        _sweeps++;
        Vector2 start = actor.Position;
        if (start != _bodies[id].Center) return false;
        end = start + velocity * _delta;
        float radius = _bodies[id].Radius + Margin;
        float left = Math.Min(start.X, end.X) - radius, right = Math.Max(start.X, end.X) + radius;
        float top = Math.Min(start.Y, end.Y) - radius, bottom = Math.Max(start.Y, end.Y) + radius;
        if (!(left >= 0 && top >= 0 && right < _width * _tile && bottom < _height * _tile))
            return false;
        uint mask = actor.CollisionMask;
        if (_hasTerrain && (mask & 1) != 0)
        {
            int x0 = (int)(left / _tile), x1 = (int)(right / _tile);
            int y0 = (int)(top / _tile), y1 = (int)(bottom / _tile);
            for (int y = y0; y <= y1; y++)
                for (int x = x0; x <= x1; x++)
                    if (_terrain[y * _width + x] != 0) return false;
        }
        if ((mask & ~1u) != 0)
        {
            int x0 = Math.Max(0, (int)((left - _largest) / Cell));
            int x1 = Math.Min(_columns - 1, (int)((right + _largest) / Cell));
            int y0 = Math.Max(0, (int)((top - _largest) / Cell));
            int y1 = Math.Min(_rows - 1, (int)((bottom + _largest) / Cell));
            for (int y = y0; y <= y1; y++)
            for (int x = x0; x <= x1; x++)
            {
                for (int i = _heads[y * _columns + x]; i >= 0; i = _bodies[i].Next)
                {
                    if (i == id) continue;
                    var b = _bodies[i];
                    Vector2 p = b.Center;
                    // _largest bounds the *cell* search. Use the actual
                    // neighbour radius for the candidate sweep so one ship
                    // cannot send all nearby MS back to the engine.
                    float other = _classic ? _largest : b.Radius;
                    if (p.X + other < left || p.X - other > right ||
                        p.Y + other < top || p.Y - other > bottom) continue;
                    // Distance to the AABB enclosing the line segment is
                    // always a lower bound on the distance to the segment.
                    float dx = Math.Max(0, Math.Abs(p.X - start.X) - Math.Abs(end.X - start.X));
                    float dy = Math.Max(0, Math.Abs(p.Y - start.Y) - Math.Abs(end.Y - start.Y));
                    if (dx * dx + dy * dy > (radius + other) * (radius + other)) continue;
                    if ((b.Node.CollisionLayer & mask) != 0) return false;
                }
            }
        }

        // Only a translation in an untransformed world. There is no slide,
        // recovery, moving platform or velocity change on this path.
        _direct++;
        if (_audit)
        {
            bool hit = actor.MoveAndSlide();
            if (actor.Position != end || actor.Velocity != velocity || hit)
            {
                if (++_differences <= 4)
                    GD.PushError($"Motion mismatch frame {Engine.GetPhysicsFrames()} slot {id} at {start} -> {end}, engine {actor.Position}, hit {hit}");
            }
            end = actor.Position;
        }
        else if (end != start) actor.Position = end;
        return true;
    }
}
