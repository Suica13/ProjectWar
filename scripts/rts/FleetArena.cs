using Godot;
using System;
using System.Diagnostics;
using System.Collections.Generic;
using V = System.Numerics.Vector2;

namespace ProjectWar.Fleet;

public partial class FleetArena : Control
{
    [Export(PropertyHint.Enum, "单舰指挥:0,百机压测:100,舰队压测:280,三百机压测:300,五百机压测:500,千机压测:1000")]
    public int Population { get; set; }

    private readonly Node2D _stage = new() { ZIndex = -10, PhysicsInterpolationMode = PhysicsInterpolationModeEnum.Off };
    private FleetRunner? _runner;
    private FleetBatches _batches = null!;
    private FleetFrame _frame = null!;
    private Design[] _designs = null!;
    private Vector2 _camera, _press;
    private bool _panning, _dragged, _loaded, _captured;
    internal const int Header=64, Footer=100;
    private Rect2 SidePanel => new(16,82,181,Captain ? 280 : 180);
    private bool _demo, _detail;
    private bool _dirty = true;
    private int _drawTick = -1, _firstTick, _minVisible;
    private double _sumVisible;
    private Vector2 _drawSize;
    private float _zoom, _notice;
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
    private Vector2 PlaySize => new(Size.X,Math.Max(1,Size.Y-Header-Footer));
    private Vector2 PlayCenter => PlaySize*.5f+Vector2.Down*Header;
    private Vector2 Center => PlayCenter+new Vector2(85,0);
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
                if (arg=="--detail") _detail=true;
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
        _append=_panning=false;
        _first=_second=-1;
        _runner?.Dispose();
        _runner = new FleetRunner(_designs,Population,!Captain,Captain);
        _frame = _runner.Read();
        Fit();
        if (_demo && Captain)
        {
            Pick(Screen(new V(-1100,-680)));
            Pick(Screen(_frame.Units[_frame.Flagships[4]].Position));
            Action(3);
            Pick(Screen(new V(-780,-370)),true);
            CheckGestures();
        }
        _last = Stopwatch.GetTimestamp();
        _seconds = _notice = 0;
        _samples.Clear();
        _minVisible=int.MaxValue;
        _firstTick=0;
        _sumVisible=0;
        _dirty=true;
    }

    private void Fit()
    {
        _camera = default;
        _zoom = Captain ? Math.Min((Size.X-290)/4500,(PlaySize.Y-30)/2900)
                        : Math.Min((Size.X-260)/6400,PlaySize.Y/(2*FleetBattle.Bounds.Y+300));
        _zoom = Math.Clamp(_zoom,.05f,1.6f);
    }

    public override void _ExitTree() { _runner?.Dispose(); _runner=null; }
    private void Flash(string text) { _message=text; _notice=1.7f; }
    private void Send(OrderKind kind, V point = default, int target = -1)
    {
        if (!Captain || _frame.Result!=Outcome.Fighting || _frame.Units[0].Hp<=0) return;
        _runner!.Submit(new FleetOrder(0,kind,point,target));
        Flash(kind switch { OrderKind.Navigate=>"航点已设定", OrderKind.Append=>"航点已追加", OrderKind.Hold=>"停止前进",
            OrderKind.Focus=>"指定优先目标", OrderKind.ClearFocus=>"恢复自主索敌",
            _=>_frame.Launching[0] ? "暂停弹射" : "舰载机依次出击" });
    }

    public override void _Process(double delta)
    {
        if (!_loaded || _runner==null) return;
        if (_runner.Fault != null) { GD.PushError(_runner.Fault.ToString()); GetTree().Quit(1); return; }
        _frame = _runner.Read();
        if (_notice>0 && (_notice-=(float)delta)<=0) _dirty=true;
        if (_detail && _frame.Tick>=200 && Captain)
        {
            _camera=G(_frame.Units[0].Position);
            _zoom=1.45f;
            _dirty=true;
        }
        bool redraw = _dirty || _drawTick!=_frame.Tick || _drawSize!=Size;
        if (redraw)
        {
            _stage.Position = Center - _camera*_zoom;
            _stage.Scale = Vector2.One * _zoom;
            _drawTick=_frame.Tick;
            _drawSize=Size;
            _dirty=false;
            QueueRedraw();
        }
        float extra = _runner.Paused || _frame.Result!=Outcome.Fighting || _frame.Stamp==0 ? 0 :
            Math.Min(FleetBattle.Dt,(float)Stopwatch.GetElapsedTime(_frame.Stamp).TotalSeconds);
        if (redraw || extra>0)
            _batches.Present(_frame,_designs,World(PlayCenter),Sim(PlaySize*.5f/_zoom),_zoom,extra,Captain ? 0 : -1,SidePanel);
        if (_bench>0 || _capture.Length>0) Sample();
    }

    private void Sample()
    {
        long now = Stopwatch.GetTimestamp();
        double duration = (now-_last)/(double)Stopwatch.Frequency;
        _last=now;
        if (_frame.Tick < (_demo ? 228 : 120)) return;
        if (!_captured && _demo && Captain && !OrdersApplied())
        {
            GD.PushError($"Gesture / navigation / focus / carrier check failed at {_frame.Tick}, waypoint {_frame.Orders[0]}, queued {_frame.Pending[0]}");
            GetTree().Quit(3);
            return;
        }
        if (!_captured && _capture.Length>0)
        {
            _captured=true;
            using var image = GetViewport().GetTexture().GetImage();
            GD.Print("Capture: ",image.SavePng(_capture));
            _last=Stopwatch.GetTimestamp();
            return;
        }
        _captured=true;
        if (_bench<=0) return;
        // Exclude PNG readback and the first frame after capture.
        if (_firstTick==0) { _firstTick=_frame.Tick; return; }
        _minVisible=Math.Min(_minVisible,_batches.Visible);
        _sumVisible+=_batches.Visible;
        _seconds+=duration;
        _samples.Add(duration*1000);
        if (_seconds<_bench) return;
        _samples.Sort();
        int n=_samples.Count;
        GD.Print($"FLEET N={Population} FPS={n/_seconds:F1} p95={_samples[(int)(n*.95)]:F2} p99={_samples[(int)(n*.99)]:F2} steps={_frame.Tick} hz={(_frame.Tick-_firstTick)/_seconds:F1} minVisible={_minVisible} avgVisible={_sumVisible/n:F1} visible={_batches.Visible} fired={_frame.Fired} hits={_frame.Hits} lost={_frame.Lost} blocked={_frame.Blocks} splash={_frame.Splash} disabled={_frame.Disabled}");
        bool advancing = (_frame.Tick-_firstTick) >= 58*_seconds;
        GetTree().Quit(_frame.Hits>0 && advancing ? 0 : 2);
    }
}
