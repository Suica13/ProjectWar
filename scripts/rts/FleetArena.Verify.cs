using Godot;
using System;
using V=System.Numerics.Vector2;

namespace ProjectWar.Fleet;

public partial class FleetArena
{
    // Exercise the same touch handlers as live play when --check-orders is set.
    // An accidental tap after a drag replaces the route and fails the snapshot check.
    private void CheckGestures()
    {
        var center=PlayCenter;
        float initial=_zoom;
        using var first=new InputEventScreenTouch { Index=0, Position=center, Pressed=true };
        using var second=new InputEventScreenTouch { Index=1, Position=center+new Vector2(120,0), Pressed=true };
        using var move=new InputEventScreenDrag { Index=1, Position=center+new Vector2(180,0) };
        Touch(first);
        Touch(second);
        Drag(move);
        if (Math.Abs(_zoom/initial-1.5f)>.001f) throw new InvalidOperationException("Pinch zoom failed");
        second.Pressed=false;
        second.Position=move.Position;
        Touch(second);
        first.Pressed=false;
        Touch(first);
        Fit();
        first.Pressed=true;
        Touch(first);
        move.Index=0;
        Drag(move);
        if (_camera.Length()<1) throw new InvalidOperationException("Touch pan failed");
        first.Pressed=false;
        first.Position=move.Position;
        Touch(first);
        Fit();
    }

    private bool OrdersApplied()
    {
        if (_frame.Reserve[0]==12 || _frame.Focus[0]!=_frame.Flagships[4] || _frame.Orders[0] is not V current) return false;
        var final=new V(-780,-370);
        if (_frame.Pending[0]==0) return V.Distance(current,final)<1;
        return _frame.Pending[0]==1 && V.Distance(current,new V(-1100,-680))<1 && V.Distance(_frame.Waypoints[0],final)<1;
    }
}
