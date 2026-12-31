using System;
using System.Numerics;
using System.Diagnostics;

namespace Thousand;

internal readonly record struct Spec(float Walk, float Speed, float Turn, float FuelMax,
    float Rate, float ReloadTime, int Magazine, float Range, float BulletSpeed,
    float Damage, float Impact, float Spread, float Muzzle, int Burst = 1, float Spacing = 0, float MuzzleSide = 0);

// No scene objects, Variant conversions or calls back into Godot in the tick loop.
// One owner steps these columns. Independent jobs only write their own index range.
internal sealed class Sim : IDisposable
{
    internal const float Dt = 1f / 60;
    internal readonly int Count;
    internal int Tick;
    internal readonly Vector2 Min, Max;
    internal readonly Grid Grid;
    internal StaticMap? Cover;
    // -1 means all units are simulated locally. External always comes from
    // the original controller, with the real muzzle pose, clip and magazine.
    internal int External = -1;
    internal bool SustainRoster;
    internal bool ExternalShot;
    internal Vector2 ExternalMuzzle, ExternalDirection;
    internal readonly int[] Team, Target, Ammo, Reserve;
    internal readonly bool[] Manual, Fire, Boost, Shot;
    internal Vector2[] Pos, Vel, NextPos, NextVel;
    internal readonly Vector2[] Aim, Move;
    internal readonly float[] Facing, Fuel, Hp, Dp, Radius, Stun, Cooldown, Reload;
    internal readonly Spec[] Specs;
    internal readonly Orders Orders;
    internal readonly Movement Movement;
    internal readonly Projectiles Projectiles;

    private readonly RangeScheduler? pool;
    internal long ThinkTime, MotionTime, TriggerTime, BallisticTime;
    internal int ParallelThreshold = 384;

    internal static Spec Default => new(70, 175, 3.14f, 145, .1f, 3, 30, 1500, 2200, 550, 55, .025f, 38);

    internal Sim(int count, int workers = 1)
    {
        if (count < 1 || count > 10000) throw new ArgumentOutOfRangeException(nameof(count));
        Count = count;
        int cols = (int)Math.Ceiling(Math.Sqrt(count * 16.0 / 9.0) / 2) * 2;
        int rows = (count + cols - 1) / cols;
        Max = new Vector2(cols * 43 + 250, rows * 43 + 230);
        Min = -Max;
        Grid = new(count, Min, Max);
        Team = new int[count]; Target = new int[count]; Ammo = new int[count]; Reserve = new int[count];
        Fire = new bool[count]; Shot = new bool[count]; Boost = new bool[count]; Manual = new bool[count];
        Pos = new Vector2[count]; Vel = new Vector2[count]; NextPos = new Vector2[count]; NextVel = new Vector2[count];
        Aim = new Vector2[count]; Move = new Vector2[count];
        Facing = new float[count]; Fuel = new float[count]; Hp = new float[count]; Dp = new float[count];
        Radius = new float[count]; Stun = new float[count]; Cooldown = new float[count]; Reload = new float[count];
        Specs = new Spec[count];
        for (int i = 0; i < count; ++i)
        {
            int team = Team[i] = i & 1;
            int pair = (i % cols) >> 1;
            int col = team == 0 ? pair : cols - 1 - pair;
            Pos[i] = new Vector2(col * 2 - cols + 1, i / cols * 2 - rows + 1) * 43;
            Facing[i] = team == 0 ? 0 : MathF.PI;
            Aim[i] = team == 0 ? Vector2.UnitX : -Vector2.UnitX;
            Target[i] = -1;
            Equip(i, Default, 3000, 17);
        }
        Grid.Rebuild(Pos);
        Orders = new Orders(this);
        Movement = new Movement(this);
        Projectiles = new Projectiles(this);
        if (workers > 1) pool = new RangeScheduler(workers);
    }

    internal void Equip(int id, Spec spec, int reserve, float radius)
    {
        Specs[id] = spec;
        Ammo[id] = spec.Magazine;
        Reserve[id] = reserve;
        Hp[id] = 10000000;
        Fuel[id] = spec.FuelMax;
        Radius[id] = radius;
    }

    // Pure CLI uses the two training-room weapon profiles from this revision.
    // The Godot bridge instead supplies its live data at spawn time.
    internal void EquipTraining()
    {
        for (int i = 0; i < Count; ++i)
        {
            bool a = Team[i] == 0;
            Spec gun = a
                ? new(159.6f,317.4f,1.95f,135,.1f,2.5f,30,1500,2000,1300,75,.05236f,67.34f,1,0,22.10f)
                : new(144,324,1.75f,110,.5f,2.5f,25,1500,1800,1380,95,.01745f,79.3f,3,.125f,29.90f);
            Equip(i,gun,a ? 150 : 125,30);
            Projectiles.EquipInfantry(i,a);
        }
    }

    internal void AddCover(float x1,float y1,float x2,float y2)
    {
        Cover ??= new StaticMap(Min,Max);
        Cover.Add(new Vector2(x1,y1),new Vector2(x2,y2));
    }

    internal void Replenish()
    {
        for (int i = 0; i < Count; ++i) Reserve[i] = Team[i] == 0 ? 150 : 125;
    }

    public void Dispose() => pool?.Dispose();

    internal void For(int count, Action<int,int> run)
    {
        if (pool == null || count < ParallelThreshold) run(0,count);
        else pool.For(count,run);
    }

    internal void Step()
    {
        long a = Stopwatch.GetTimestamp();
        for (int i = 0; i < Count; ++i)
            if (Stun[i] > 0) Stun[i] = MathF.Max(0, Stun[i] - Dt);
        Orders.Think();
        long b = Stopwatch.GetTimestamp();
        Movement.Step();
        (Pos, NextPos) = (NextPos, Pos);
        (Vel, NextVel) = (NextVel, Vel);
        Grid.Rebuild(Pos);
        long c = Stopwatch.GetTimestamp();
        Orders.Trigger();
        if (External >= 0)
        {
            Shot[External] = ExternalShot;
            ExternalShot = false;
        }
        long d = Stopwatch.GetTimestamp();
        Projectiles.Step();
        // Keep a full load during long soaks. Never resurrect eliminated units,
        // reset DP or disturb reload/knockback timing.
        if (SustainRoster)
            for (int i=0; i<Count; ++i)
                if (Hp[i] is > 0 and < 5000000) Hp[i] = 10000000;
        ++Tick;
        ThinkTime += b - a;
        MotionTime += c - b;
        TriggerTime += d - c;
        BallisticTime += Stopwatch.GetTimestamp() - d;
    }
}
