using System;
using System.Diagnostics;
using System.Numerics;
using System.Text.Json;
using System.Runtime.InteropServices;

namespace Thousand;

internal static class Program
{
    static int Main(string[] args)
    {
        try
        {
            CheckGrid();
            SchedulerChecks.Run();
            BallisticAuditChecks.Run();
            ReplayChecks.Run();
            StaticMapChecks.Run();
            ReplicaChecks.Run();
            MovementChecks.Run();
            OrderChecks.Run();
            ProjectileChecks.Run();
            Console.WriteLine("PASS scheduler, ballistic audit, replay, static map, replica, grid, movement, orders, projectiles");
            int ticks = args.Length == 0 ? 600 : int.Parse(args[0]);
            if (ticks is < 60 or > 216000) throw new ArgumentException("Expected 60..216000 ticks.");
            foreach (int n in new[] { 36, 100, 200, 300, 500, 1000 })
            {
                ulong first = Measure(n, 1, ticks);
                ulong parallel = Measure(n, 4, ticks);
                if (first != parallel) throw new InvalidOperationException("Worker-dependent result: " + n);
            }
            return 0;
        }
        catch (Exception e) { Console.Error.WriteLine(e); return 1; }
    }

    static void CheckGrid()
    {
        var r = new Random(747);
        var p = new Vector2[1000];
        var g = new Grid(p.Length, new(-510), new(510));
        var seen = new int[p.Length];
        for (int k = 1; k <= 100; ++k)
        {
            for (int i = 0; i < p.Length; ++i) p[i] = new(r.Next(-510,511), r.Next(-510,511));
            g.Rebuild(p);
            Vector2 a = new(r.Next(-900, 510), r.Next(-900, 510));
            var b = a + new Vector2(r.Next(1,1000),r.Next(1,1000));
            foreach (int id in g.Query(a,b))
            {
                if (seen[id] == k) throw new InvalidOperationException("Duplicate candidate.");
                seen[id] = k;
            }
            for (int i=0; i<p.Length; ++i)
                if (Vector2.Clamp(p[i],a,b) == p[i] && seen[i] != k)
                    throw new InvalidOperationException("Missing candidate.");
        }
    }

    static void Hash<T>(ref ulong h, T[] values) where T:unmanaged
    {
        foreach (byte b in MemoryMarshal.AsBytes(values.AsSpan()))
            h = unchecked((h ^ b) * 1099511628211UL);
    }

    static ulong Measure(int count, int workers, int ticks)
    {
        using var s = new Sim(count,workers);
        s.EquipTraining();
        s.SustainRoster = true;
        for (int i=0; i<120; ++i) s.Step();
        var p = s.Projectiles;
        long shots=p.Fired, hits=p.Hits, decisions=s.Orders.Decisions;
        s.ThinkTime = s.MotionTime = s.TriggerTime = s.BallisticTime = 0;
        var wall = new long[ticks];
        int high=0, resupply=0;
        ulong hash = 14695981039346656037UL;
        long allocations=GC.GetTotalAllocatedBytes(true);
        for (int k=0; k<ticks; ++k)
        {
            // Long soaks must not turn into an empty battlefield after the last magazine.
            if (k > 0 && k % 1200 == 0) { s.Replenish(); ++resupply; }
            long start=Stopwatch.GetTimestamp();
            s.Step();
            wall[k]=Stopwatch.GetTimestamp()-start;
            high=Math.Max(high, p.Count);
            if (k%30==0 || k+1==ticks)
            {
                Hash(ref hash,s.Pos); Hash(ref hash,s.Vel); Hash(ref hash,s.Hp); Hash(ref hash,s.Stun);
                Hash(ref hash,s.Dp); Hash(ref hash,s.Fuel); Hash(ref hash,s.Ammo); Hash(ref hash,s.Shot);
                Hash(ref hash,s.Facing); Hash(ref hash,s.Target);
                Hash(ref hash,s.Reserve); Hash(ref hash,s.Cooldown); Hash(ref hash,s.Reload);
                Hash(ref hash,s.Movement.Boosting); Hash(ref hash,s.Movement.Overheated);
                Hash(ref hash,p.Shield);
                // Also check the shots still travelling, not just accumulated damage.
                hash = unchecked((hash ^ (uint)p.Count) * 1099511628211UL);
                for (int j=0; j<p.Count; ++j)
                {
                    Vector2 x = p.Position(j), v = p.Velocity(j);
                    if (!float.IsFinite(x.LengthSquared() + v.LengthSquared()))
                        throw new InvalidOperationException($"Invalid projectile {count}/{k}/{j}");
                    hash = unchecked((hash ^ BitConverter.SingleToUInt32Bits(x.X)) * 1099511628211UL);
                    hash = unchecked((hash ^ BitConverter.SingleToUInt32Bits(x.Y)) * 1099511628211UL);
                    hash = unchecked((hash ^ BitConverter.SingleToUInt32Bits(v.X)) * 1099511628211UL);
                    hash = unchecked((hash ^ BitConverter.SingleToUInt32Bits(v.Y)) * 1099511628211UL);
                }
                for (int i=0;i<count;++i)
                {
                    if (!float.IsFinite(s.Pos[i].LengthSquared()+s.Vel[i].LengthSquared()+s.Facing[i]+s.Hp[i]+s.Fuel[i]+s.Stun[i]+s.Dp[i]+p.Shield[i]+s.Cooldown[i]+s.Reload[i]) || s.Hp[i] <= 0
                        || Vector2.Clamp(s.Pos[i],s.Min,s.Max)!=s.Pos[i] || s.Ammo[i]<0 || s.Reserve[i]<0)
                        throw new InvalidOperationException($"Invalid state {count}/{k}/{i}");
                }
            }
        }
        long bytes=GC.GetTotalAllocatedBytes(true)-allocations;
        long total=0;
        foreach (long t in wall) total+=t;
        Array.Sort(wall);
        if (p.Dropped>0 || p.Hits==hits || p.Fired==shots || s.Orders.Requests!=p.Fired)
            throw new InvalidOperationException($"Missing fire/hits, or dropped shots {p.Dropped}, {count}, {p.Fired}, {p.Hits}");
        double Ms(long dt) => Math.Round(1e3 * dt / Stopwatch.Frequency, 5);
        double Avg(long dt) => Ms(dt/ticks);
        Console.WriteLine(JsonSerializer.Serialize(new {count,workers,ticks,ms=Avg(total),
            p95=Ms(wall[(ticks-1)*95/100]), p99=Ms(wall[(ticks-1)*99/100]), worst=Ms(wall[^1]),
            ai=Avg(s.ThinkTime), move=Avg(s.MotionTime), trigger=Avg(s.TriggerTime), round=Avg(s.BallisticTime),
            allocatedBytes=bytes, bytesPerTick=Math.Round((double)bytes/ticks,3), fired=p.Fired-shots,hits=p.Hits-hits, peak=high, dropped=p.Dropped,
            plans=s.Orders.Decisions-decisions, resupply, digest=hash.ToString("X16")}));
        return hash;
    }
}
