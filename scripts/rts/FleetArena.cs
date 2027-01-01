using Godot;
using System;
using System.Diagnostics;
using System.Collections.Generic;
using V = System.Numerics.Vector2;

namespace ProjectWar.Fleet;

public partial class FleetArena : Control
{
    [Export(PropertyHint.Enum, "单舰指挥:0,百机压测:100,舰队压测:280,三百机压测:300,五百机压测:500")]
    public int Population { get; set; }

    private readonly Node2D _stage = new() { ZIndex = -10, PhysicsInterpolationMode = PhysicsInterpolationModeEnum.Off };
    private FleetRunner? _runner;
    private FleetBatches _batches = null!;
    private FleetFrame _frame = null!;
    private Design[] _designs = null!;
    private Vector2 _camera, _press;
    private bool _panning, _dragged, _loaded, _captured;
    private bool _demo;
    private float _zoom, _elapsed, _notice;
    private string _message = "", _capture = "";
    private int _bench;
    private long _last;
    private double _seconds;
    private readonly List<double> _samples = new();
    private readonly Vector2[] _stars = new Vector2[1450];
    private static readonly Color Blue = new("6be4ff"), Red = new("ff877d"), White = new("e2f2ff"),
        Dim = new("9bb8cf"), Gold = new("ffd586"), Panel = new("081623f5"), Line = new("29475e");
    private static V Sim(Vector2 p) => new(p.X,p.Y);
    private static Vector2 G(V p) => new(p.X,p.Y);
    private bool Captain => Population == 0;
    private Vector2 Center => Size * .5f + new Vector2(59,4);
    private Vector2 Screen(V p) => Center + (G(p)-_camera)*_zoom;
    private V World(Vector2 p) => Sim(_camera+(p-Center)/_zoom);

    public override async void _Ready()
    {
        try
        {
            foreach (string arg in OS.GetCmdlineUserArgs())
            {
                if (arg.StartsWith("--fleet=")) Population = int.Parse(arg[8..]);
                if (arg.StartsWith("--bench=")) _bench = int.Parse(arg[8..]);
                if (arg.StartsWith("--capture=")) _capture = arg[10..];
                if (arg=="--check-orders") _demo = true;
            }
            if (_bench>0)
            {
                DisplayServer.WindowSetVsyncMode(DisplayServer.VSyncMode.Disabled);
                Engine.MaxFps = 0;
            }
            var rng = new Random(796);
            for (int i=0;i<_stars.Length;i++) _stars[i] = new Vector2(rng.NextSingle(),rng.NextSingle());
            AddStars();
            AddChild(_stage);
            _batches = new FleetBatches(_stage);
            _designs = FleetCatalog.Read(path=>FileAccess.GetFileAsString("res://"+path),Captain);
            await _batches.Bake(_stage,_designs);
            if (!IsInsideTree()) return;
            StartBattle();
            _loaded = true;
        }
        catch (Exception ex) { GD.PushError(ex.ToString()); GetTree().Quit(1); }
    }

    private void StartBattle()
    {
        _runner?.Dispose();
        _runner = new FleetRunner(_designs,Population,!Captain,Captain);
        _frame = _runner.Read();
        Fit();
        if (_demo && Captain)
        {
            Pick(Screen(new V(-1100,-680)));
            Pick(Screen(_frame.Units[_frame.Flagships[4]].Position));
            Action(2);
        }
        _last = Stopwatch.GetTimestamp();
        _seconds = _elapsed = _notice = 0;
        _samples.Clear();
    }

    private void Fit()
    {
        _camera = default;
        _zoom = Captain ? Math.Min((Size.X-340)/4500,(Size.Y-195)/2900)
                        : Math.Min((Size.X-260)/5800,(Size.Y-150)/6500);
        _zoom = Math.Clamp(_zoom,.05f,1.6f);
    }

    public override void _ExitTree() { _runner?.Dispose(); _runner=null; }
    private void Flash(string text) { _message=text; _notice=1.7f; }
    private void Send(OrderKind kind, V point = default, int target = -1)
    {
        if (!Captain || _frame.Result!=Outcome.Fighting || _frame.Units[0].Hp<=0) return;
        _runner!.Submit(new FleetOrder(0,kind,point,target));
        Flash(kind switch { OrderKind.Navigate=>"航点已设定", OrderKind.Hold=>"停止前进",
            OrderKind.Focus=>"指定优先目标", OrderKind.ClearFocus=>"恢复自主索敌",
            _=>_frame.Launching[0] ? "暂停弹射" : "舰载机依次出击" });
    }

    private void Pick(Vector2 p)
    {
        if (!Captain || p.Y<65 || p.Y>Size.Y-100 || new Rect2(16,82,181,179).HasPoint(p)) return;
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
        else Send(OrderKind.Navigate, World(p));
    }

    private void Zoom(Vector2 pos,float factor)
    {
        var before = G(World(pos));
        _zoom = Math.Clamp(_zoom * factor,.05f,1.6f);
        _camera = before - (pos-Center)/_zoom;
    }
    private Rect2 ButtonBox(int i) => new(15+i*(Size.X-21)/7,Size.Y-62,(Size.X-21)/7-9,46);
    private void Action(int i)
    {
        switch(i)
        {
            case 0: Send(OrderKind.Hold); break;
            case 1: Send(OrderKind.ClearFocus); break;
            case 2: if (_frame.Reserve[0]>0) Send(OrderKind.Launch); break;
            case 3: _camera=G(_frame.Units[0].Position); _zoom=.65f; break;
            case 4: Fit(); break;
            case 5: if (_frame.Result==Outcome.Fighting) _runner!.Paused=!_runner.Paused; break;
            case 6: StartBattle(); break;
        }
    }
    public override void _Input(InputEvent e)
    {
        if (!_loaded || _runner==null) return;
        if (e is InputEventKey {Pressed:true,Echo:false} k)
        {
            int index = k.Keycode switch { Key.H=>0, Key.X=>1, Key.E=>2, Key.F=>3, Key.Home=>4, Key.Space=>5, Key.R=>6, _=>-1 };
            if (index>=0) Action(index);
        }
        if (e is InputEventMagnifyGesture mag) Zoom(mag.Position,mag.Factor);
        if (e is InputEventMouseButton b)
        {
            if (b.ButtonIndex==MouseButton.WheelUp || b.ButtonIndex==MouseButton.WheelDown)
            {
                if (b.Pressed) Zoom(b.Position,b.ButtonIndex==MouseButton.WheelUp ? 1.18f : 1/1.18f);
                return;
            }
            if (b.Pressed)
            {
                for (int i=0;i<7;i++)
                    if (ButtonBox(i).HasPoint(b.Position)) { Action(i); return; }
                _press=b.Position;
                _panning=true;
                _dragged=false;
            }
            else if (_panning)
            {
                _panning=false;
                if (!_dragged && b.ButtonIndex!=MouseButton.Middle) Pick(b.Position);
            }
        }
        if (_panning && e is InputEventMouseMotion m)
        {
            if (_press.DistanceTo(m.Position)>5) _dragged=true;
            if (_dragged) _camera-=m.Relative/_zoom;
        }
    }

    public override void _Process(double delta)
    {
        if (!_loaded || _runner==null) return;
        if (_runner.Fault != null) { GD.PushError(_runner.Fault.ToString()); GetTree().Quit(1); return; }
        _frame = _runner.Read();
        _notice -= (float)delta;
        _elapsed += (float)delta;
        _stage.Position = Center - _camera*_zoom;
        _stage.Scale = Vector2.One * _zoom;
        float extra = _runner.Paused || _frame.Result!=Outcome.Fighting || _frame.Stamp==0 ? 0 :
            Math.Min(FleetBattle.Dt,(float)Stopwatch.GetElapsedTime(_frame.Stamp).TotalSeconds);
        _batches.Present(_frame,_designs,Sim(_camera),Sim(Size*.5f/_zoom)+new V(60/_zoom),_zoom,extra, Captain ? 0 : -1);
        QueueRedraw();
        if (_bench>0 || _capture.Length>0) Sample();
    }

    private void Sample()
    {
        long now = Stopwatch.GetTimestamp();
        double duration = (now-_last)/(double)Stopwatch.Frequency;
        _last=now;
        if (_frame.Tick < (_demo ? 228 : 120)) return;
        if (!_captured && _capture.Length>0)
        {
            _captured=true;
            if (_demo && Captain && (_frame.Reserve[0]==12 || _frame.Focus[0]<0 ||
                _frame.Orders[0] is not V order || V.Distance(order,new V(-1100,-680))>1))
            {
                GD.PushError("Navigation / focus / carrier check failed");
                GetTree().Quit(3);
                return;
            }
            using var image = GetViewport().GetTexture().GetImage();
            GD.Print("Capture: ",image.SavePng(_capture));
            _last=Stopwatch.GetTimestamp();
            return;
        }
        if (_bench<=0) return;
        _seconds+=duration;
        _samples.Add(duration*1000);
        if (_seconds<_bench) return;
        _samples.Sort();
        int n=_samples.Count;
        GD.Print($"FLEET N={Population} FPS={n/_seconds:F1} p95={_samples[(int)(n*.95)]:F2} p99={_samples[(int)(n*.99)]:F2} steps={_frame.Tick} hz={_frame.Hz:F1} visible={_batches.Visible} fired={_frame.Fired} hits={_frame.Hits} lost={_frame.Lost}");
        GetTree().Quit(_frame.Hits>0 ? 0 : 2);
    }
}
