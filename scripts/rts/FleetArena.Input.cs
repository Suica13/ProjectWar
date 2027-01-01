using Godot;
using System;
using V = System.Numerics.Vector2;

namespace ProjectWar.Fleet;

public partial class FleetArena
{
    private bool _append, _gesture;
    private int _first=-1, _second=-1;
    private Vector2 _a, _b;

    private void Pick(Vector2 p, bool append=false)
    {
        if (!Captain || p.Y<65 || p.Y>Size.Y-100 || SidePanel.HasPoint(p)) return;
        int target=-1;
        float best=float.MaxValue;
        for(int i=0;i<_frame.Units.Length;i++)
        {
            ref readonly var u = ref _frame.Units[i];
            if (u.Hp<=0 || u.Fleet<4) continue;
            Vector2 local = (p-Screen(u.Position)).Rotated(-u.Angle);
            float half = _designs[u.Design].HalfHull*_zoom;
            local.X -= Math.Clamp(local.X,-half,half);
            float d = local.Length();
            if (d <= Math.Max(12,_designs[u.Design].Radius*_zoom+6) && d<best) { best=d;target=i; }
        }
        if (target>=0) Send(OrderKind.Focus,target:target);
        else if (append || _append)
        {
            if (_frame.Pending[0]>=FleetBattle.MaxWaypoints-1) Flash("航线已满，最多 8 个航点");
            else Send(OrderKind.Append, World(p));
        }
        else Send(OrderKind.Navigate, World(p));
    }

    private void Zoom(Vector2 pos,float factor)
    {
        var before = G(World(pos));
        _zoom = Math.Clamp(_zoom * factor,.05f,1.6f);
        _camera = before - (pos-Center)/_zoom;
    }

    private Rect2 ButtonBox(int i)
    {
        float step=(Size.X-21)/(Captain ? 8 : 3);
        return new(15+(Captain ? i : i-5)*step,Size.Y-62,step-9,46);
    }

    private void Action(int i)
    {
        if (i<4 && (!Captain || _frame.Units[0].Hp<=0 || _frame.Result!=Outcome.Fighting)) return;
        switch(i)
        {
            case 0: _append=!_append; Flash(_append?"点空域追加航点":"点空域重设航线"); break;
            case 1: _append=false; Send(OrderKind.Hold); break;
            case 2: Send(OrderKind.ClearFocus); break;
            case 3: if (_frame.Reserve[0]>0) Send(OrderKind.Launch); break;
            case 4: _camera=G(_frame.Units[0].Position); _zoom=.85f; break;
            case 5: Fit(); break;
            case 6: if (_frame.Result==Outcome.Fighting) _runner!.Paused=!_runner.Paused; break;
            case 7: StartBattle(); break;
        }
    }

    private void Tap(Vector2 position, bool append=false)
    {
        for (int i=Captain ? 0 : 5;i<8;i++)
            if (ButtonBox(i).HasPoint(position)) { Action(i); return; }
        Pick(position,append);
    }

    private void Touch(InputEventScreenTouch t)
    {
        if (t.Pressed)
        {
            if (_first<0) { _first=t.Index; _press=_a=t.Position; _gesture=false; }
            else if (_second<0 && t.Index!=_first) { _second=t.Index; _b=t.Position; _gesture=true; }
        }
        else if (t.Index==_second) _second=-1;
        else if (t.Index==_first)
        {
            bool tap=!_gesture && !t.Canceled && _press.DistanceSquaredTo(t.Position)<100;
            _first=_second;
            _second=-1;
            _a=_b;
            if (tap) Tap(t.Position);
        }
    }

    private void Drag(InputEventScreenDrag drag)
    {
        if (drag.Index!=_first && drag.Index!=_second) return;
        if (_second>=0)
        {
            var center=(_a+_b)*.5f;
            float span=_a.DistanceTo(_b);
            if (drag.Index==_first) _a=drag.Position; else _b=drag.Position;
            if (span>1) Zoom(center,_a.DistanceTo(_b)/span);
            _camera+=(center-(_a+_b)*.5f)/_zoom;
        }
        else
        {
            if (_press.DistanceSquaredTo(drag.Position)>=100) _gesture=true;
            if (_gesture) _camera+=(_a-drag.Position)/_zoom;
            _a=drag.Position;
        }
    }

    public override void _Input(InputEvent e)
    {
        if (!_loaded || _runner==null) return;
        // Godot may emit a synthetic mouse event alongside each native touch.
        if (e.Device==-1 && e is InputEventMouse or InputEventScreenTouch or InputEventScreenDrag) return;
        _dirty=true;
        if (e is InputEventScreenTouch t) { Touch(t); return; }
        if (e is InputEventScreenDrag d) { Drag(d); return; }
        if (e is InputEventKey {Pressed:true,Echo:false} k)
        {
            int index = k.Keycode switch { Key.Q=>0, Key.H=>1, Key.X=>2, Key.E=>3, Key.F=>4, Key.Home=>5, Key.Space=>6, Key.R=>7, _=>-1 };
            if (index>=0) Action(index);
        }
        if (_first<0 && e is InputEventMagnifyGesture mag) Zoom(mag.Position,mag.Factor);
        if (e is InputEventMouseButton b)
        {
            if (b.ButtonIndex==MouseButton.WheelUp || b.ButtonIndex==MouseButton.WheelDown)
            {
                if (b.Pressed) Zoom(b.Position,b.ButtonIndex==MouseButton.WheelUp ? 1.18f : 1/1.18f);
                return;
            }
            if (b.ButtonIndex is not (MouseButton.Left or MouseButton.Right or MouseButton.Middle)) return;
            if (b.Pressed)
            {
                _press=b.Position;
                _panning=true;
                _dragged=false;
            }
            else if (_panning)
            {
                _panning=false;
                if (!_dragged && b.ButtonIndex!=MouseButton.Middle && _press.DistanceSquaredTo(b.Position)<25)
                    Tap(b.Position,b.ShiftPressed);
            }
        }
        if (_panning && e is InputEventMouseMotion m)
        {
            if (_press.DistanceSquaredTo(m.Position)>=25) _dragged=true;
            if (_dragged) _camera-=m.Relative/_zoom;
        }
    }
}
