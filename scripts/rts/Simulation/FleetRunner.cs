using System;
using System.Diagnostics;
using System.Numerics;
using System.Threading;
using System.Collections.Concurrent;

namespace ProjectWar.Fleet;

// Three owners: writing thread, published slot, and display. A slow frame can
// skip older publications. It cannot stall the world or observe a partial step.
public sealed class FleetFrame
{
    internal FleetBattle.Unit[] Units;
    internal readonly FleetBattle.GroundSeat[]? Ground;
    internal readonly record struct GunPose(float Traverse, float Damage, float Ready, int Target, int ShotTick, Vector2 Port);
    internal readonly GunPose[] Guns;
    public int Blocks, Splash, Disabled;
    internal FleetBattle.Projectile[] Rounds;
    internal FleetBattle.Flash[] Flashes;
    public readonly Vector2[] Centers = new Vector2[8];
    public readonly int[] Strength = new int[8];
    public readonly int[] Flagships = new int[8], Reserve = new int[8];
    internal readonly Vector2[] Waypoints = new Vector2[FleetBattle.WingCount*(FleetBattle.MaxWaypoints-1)];
    internal readonly int[] Pending = new int[FleetBattle.WingCount];
    public readonly Vector2?[] Orders = new Vector2?[8];
    public readonly int[] Focus = new int[8];
    public readonly bool[] Launching = new bool[8];
    public int Tick, Count, Fired, Hits, Lost;
    public Outcome Result;
    public double AverageMs, PeakMs, Hz;
    public long Stamp;
    internal FleetFrame(FleetBattle battle)
    {
        Guns = new GunPose[battle.GunCount];
        Units = new FleetBattle.Unit[battle.Units.Length];
        if (battle._ground != null) Ground = new FleetBattle.GroundSeat[Units.Length];
        Rounds = new FleetBattle.Projectile[battle._rounds.Length];
        Flashes = new FleetBattle.Flash[battle.Flashes.Length];
        Copy(battle);
    }
    internal void Copy(FleetBattle battle)
    {
        Tick = battle.Tick;
        Result = battle.Result;
        Count = battle.InFlight;
        Hits = battle.Hits;
        Fired = battle.Fired;
        Lost = battle.Lost;
        Blocks = battle.ShieldBlocks;
        Splash = battle.SplashHits;
        Disabled = battle.LostGuns;
        for (int i=0;i<Guns.Length;i++)
        {
            ref readonly var gun = ref battle.Guns[i];
            Guns[i] = new GunPose(gun.Traverse,gun.Damage,gun.Ready,gun.Target,gun.ShotTick,gun.LastPort);
        }
        Array.Copy(battle.Units, Units, Units.Length);
        if (Ground != null) Array.Copy(battle._ground!, Ground, Units.Length);
        if (Count > Rounds.Length) Array.Resize(ref Rounds, battle._rounds.Length);
        Array.Copy(battle._rounds, Rounds, Count);
        Array.Copy(battle.Flashes, Flashes, Flashes.Length);
        for (int f=0;f<8;f++)
        {
            Centers[f] = battle.Center(f);
            Flagships[f] = battle.Flagships[f];
            Focus[f] = battle.Focus[f];
            Launching[f] = battle.Launching[f];
            Reserve[f] = battle.Reserve[f];
            Strength[f] = battle.Alive(f);
            Orders[f] = battle.OrderAt(f);
            var points=battle.Pending(f);
            Pending[f]=points.Length;
            points.CopyTo(Waypoints.AsSpan(f*(FleetBattle.MaxWaypoints-1)));
        }
    }
}

public sealed class FleetRunner : IDisposable
{
    private readonly FleetBattle _battle;
    private readonly Thread _worker;
    private readonly ConcurrentQueue<FleetOrder> _orders = new();
    private readonly object _gate = new();
    private FleetFrame _write, _latest, _read;
    private volatile bool _quit;
    public volatile bool Paused;
    public volatile Exception? Fault;

    public FleetRunner(Design[] designs, int count, bool endurance, bool singleShip = false)
    {
        _battle = new FleetBattle(designs, count, endurance, singleShip);
        _write = new(_battle);
        _latest = new(_battle);
        _read = new(_battle);
        _worker = new Thread(Run) { IsBackground = true, Name = "Fleet simulation" };
        _worker.Start();
    }

    public void Submit(FleetOrder intent) => _orders.Enqueue(intent);
    public FleetFrame Read()
    {
        lock (_gate)
        {
            if (_latest.Tick > _read.Tick) (_latest, _read) = (_read, _latest);
            return _read;
        }
    }

    private void Run()
    {
        try
        {
            var watch = Stopwatch.StartNew();
            double deadline = 0, start = 0, sum = 0, peak = 0, avg = 0, max = 0, hz = 0;
            int ticks = 0;
            while (!_quit)
            {
                double now = watch.Elapsed.TotalSeconds;
                if (Paused)
                {
                    Thread.Sleep(6);
                    deadline = start = watch.Elapsed.TotalSeconds;
                    sum = peak = ticks = 0;
                    continue;
                }
                if (now < deadline) { Thread.Sleep(1); continue; }
                // Discard wall-time debt after a suspension, never change the physics step.
                deadline = Math.Max(deadline + 1.0/60, now - .05);
                while (_orders.TryDequeue(out var order)) _battle.GiveOrder(order);
                long t = Stopwatch.GetTimestamp();
                _battle.Step();
                _write.Copy(_battle);
                double ms = Stopwatch.GetElapsedTime(t).TotalMilliseconds;
                sum += ms;
                peak = Math.Max(peak,ms);
                ticks++;
                if (now - start >= .5)
                {
                    avg = sum/ticks;
                    max = peak;
                    hz = ticks/(now-start);
                    start = now;
                    sum = peak = ticks = 0;
                }
                _write.Stamp = Stopwatch.GetTimestamp();
                _write.AverageMs = avg;
                _write.PeakMs = max;
                _write.Hz = hz;
                lock (_gate) (_latest,_write) = (_write,_latest);
                if (_battle.Result != Outcome.Fighting) return;
            }
        }
        catch (Exception e) { Fault = e; }
    }

    public void Dispose()
    {
        _quit = true;
        _worker.Join();
    }
}
