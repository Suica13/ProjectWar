using Godot;
using System;

namespace ProjectWar.Battle;

// The mask is redrawn at its normal cadence. Keep the instance rows here so
// the scene sees only the counters and the draw commands, never a roster copy.
public partial class WarShadowBatch : RefCounted
{
    private static readonly StringName Detail = "_draw_detail", Soft = "_draw_soft";
    private float[] _rows = [];
    private MultiMesh? _mesh;
    private bool _dirty;
    private int _visible;
    public int used { get; private set; }
    public int detailed { get; private set; }
    public int simplified { get; private set; }

    // Only inspected by the diagnostic fixture, not read back during play.
    public float[] rows() => _rows;

    public void begin(MultiMesh? mesh, int count)
    {
        detailed = simplified = used = 0;
        bool changed = !ReferenceEquals(_mesh, mesh);
        _mesh = mesh;
        if (mesh == null || (!changed && _rows.Length >= count * 8)) return;
        if (_rows.Length < count * 8)
        {
            int n = (int)System.Numerics.BitOperations.RoundUpToPowerOf2((uint)count);
            _rows = new float[n * 8];
            for (int i = 0; i < _rows.Length; i += 8)
                _rows[i] = _rows[i + 5] = 1;
        }
        mesh.VisibleInstanceCount = -1;
        mesh.InstanceCount = _rows.Length / 8;
        _visible = -1;
        _dirty = true;
    }

    public void submit()
    {
        if (_mesh == null) return;
        if (_dirty && used != 0)
        {
            _mesh.Buffer = _rows;
            _dirty = false;
        }
        if (_visible != used) _mesh.VisibleInstanceCount = _visible = used;
    }

    public void collect(WarBattleGrid grid, WarUnitState? player, Node2D canvas, Rect2 bounds,
        Vector2 direction, Vector2 focus, double distanceSquared, int limit)
    {
        // Player always gets the first detail slot. An airborne unit doesn't
        // consume the detail budget, even when the camera follows it.
        if (player != null && player.CastsShadow)
            Paint(player, player.Body.Position, canvas, direction, true);
        foreach (var seat in grid.Seats)
        {
            if (seat == player || !seat.CastsShadow) continue;
            Vector2 pos = seat.Body.Position;
            if (!bounds.HasPoint(pos) && !seat.ShadowOutsideBounds) continue;
            Paint(seat, pos, canvas, direction, detailed < limit && pos.DistanceSquaredTo(focus) < distanceSquared);
        }
    }

    public void paint_one(WarUnitState seat, Node2D canvas, Vector2 direction, bool detail)
        => Paint(seat, seat.Body.Position, canvas, direction, detail);

    private void Paint(WarUnitState seat, Vector2 pos, Node2D canvas, Vector2 direction, bool detail)
    {
        if (seat.ShadowInAir)
        {
            ++simplified;
            canvas.Call(Soft, pos + direction * 12.73f, true, seat.elevation);
            return;
        }
        Vector2 origin = pos + new Vector2(seat.Display.Position.X, 0)
            + direction * (float)(12.0 + Math.Max(0, seat.elevation) * 0.45);
        if (detail)
        {
            ++detailed;
            canvas.Call(Detail, seat.Display, origin);
            return;
        }
        ++simplified;
        int i = used * 8;
        if (_mesh == null || i >= _rows.Length)
        {
            canvas.Call(Soft, origin, false, 0.0);
            return;
        }
        ++used;
        if (_rows[i + 3] == origin.X && _rows[i + 7] == origin.Y) return;
        _rows[i + 3] = origin.X;
        _rows[i + 7] = origin.Y;
        _dirty = true;
    }
}

public partial class WarMotorKernel
{
    internal bool ShipShadow => _ship;
}

public partial class WarUnitState
{
    internal bool CastsShadow => presentation_active && !exploded && !silhouette && !submerged && !in_space;
    internal bool ShadowOutsideBounds => is_player || _motor.ShipShadow;

    // Match UnitEnvironment.airborne: a disabled carrier still casts a soft
    // shadow, a falling cliff casualty keeps the ground projection.
    internal bool ShadowInAir => !in_space && (flying || (elevation > 15 && !cliff_fall) ||
        (_motor.Flies && stun_remaining <= 0) || mount_info.Count != 0);
}
