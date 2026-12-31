using System;
using System.Numerics;

namespace Thousand;

internal static class ReplicaChecks
{
    private static void Require(bool condition, string reason)
    {
        if (!condition) throw new InvalidOperationException("Replica: " + reason);
    }

    private static bool Near(float a, float b) => MathF.Abs(a - b) < .0001f;

    internal static void Run()
    {
        var r = new Replica(2);
        r.Sample(0);
        Require(!r.Valid[0] && !r.Alive[1], "unused slots stay hidden");
        var travel = new Vector2(100, 0);
        var start = new Vector2(20, 5);
        float turn = MathF.PI - 0.08f;
        Require(r.Push(0, 1, start, travel, turn, false, true), "first sample");
        Require(r.Push(0, 1.1, start + new Vector2(10, 0), travel * .5f, -turn, true, false),
            "second sample");
        Require(!r.Push(0, 1.1, default, default, 0, false, false, false), "reject duplicate death");
        Require(!r.Push(0, .98, default, default, 0, false, false, teleport: true), "reject old teleport");
        Require(!r.Push(0, 2, default, default, float.NaN, false, false), "reject bad data before time update");
        Require(!r.Push(-1, 1, default, default, 0, false, false), "invalid slot id");
        r.Sample(1.15);
        Require(Near(r.Pos[0].X, 25) && Near(r.Vel[0].X, 75) && Near(r.Pos[0].Y, 5), "interpolation");
        Require(Near(MathF.Abs(r.Facing[0]), MathF.PI), "shortest rotation through +/- pi");
        Require(!r.Fire[0] && r.Boost[0], "do not apply future trigger early");
        r.Sample(1.20);
        Require(r.Fire[0] && !r.Boost[0] && Near(r.Pos[0].X, 30), "discrete event boundary");
        r.Sample(1.25);
        Require(Near(r.Pos[0].X, 32.5f) && !r.Stale[0], "inter-packet extrapolation");
        r.Sample(1.25);
        Require(Near(r.Pos[0].X, 32.5f), "no accumulated extrapolation");
        r.Sample(1.31);
        Require(Near(r.Pos[0].X, 35) && r.Vel[0] == Vector2.Zero && r.Stale[0] &&
            !r.Fire[0] && !r.Boost[0], "bounded extrapolation and stale FX");
        Require(r.Accepted == 2 && r.Rejected == 4, "packet accounting");

        var jump = new Vector2(500, 90);
        r.Push(0, 1.32, jump, default, 0, true, false);
        r.Sample(1.34);
        Require(r.Pos[0] == jump && !r.Stale[0], "large discontinuity resets the ring");
        jump.X += 3;
        r.Push(0, 1.35, jump, default, 0, false, true, teleport: true);
        r.Sample(1.37);
        Require(r.Pos[0] == jump, "explicit short teleport");
        r.Push(0, 1.39, jump, travel, 0, true, true, alive: false);
        r.Sample(1.40);
        Require(r.Valid[0] && !r.Alive[0] && !r.Fire[0] && !r.Boost[0] &&
            r.Pos[0] == jump && r.Vel[0] == default, "death is immediate even during buffering");
        jump.Y += 4;
        r.Push(0, 1.41, jump, default, 0, false, false, life: 1);
        Require(!r.Push(0, 1.50, start, default, 0, false, false, alive: false, life: 0), "old life");
        r.Sample(1.43);
        Require(r.Alive[0] && r.Pos[0] == jump, "spawn has no previous-life trail");
        jump.X -= 10;
        r.Push(0, 1.44, jump, default, 0, false, false, life: 2);
        r.Sample(1.45);
        Require(r.Pos[0] == jump, "life change without received death");

        for (int j = 0; j <= 100; ++j)
            r.Push(1, 1.0 + j * .01, new Vector2(j, 0), travel, 0, j % 2 == 0, true);
        r.Sample(2.005);
        Require(Near(r.Pos[1].X, 90.5f) && r.Fire[1] && r.Boost[1], "ring wrap and step flags");
        Require(r.Pos[0] == jump && r.Stale[0], "independent slot histories");

        // Even when remote fire is continuously visible, no Sim actor ID
        // or grid cell belongs to it. A local lone AI must stay unarmed.
        var alone = new Sim(1);
        float hp = alone.Hp[0];
        for (int i = 0; i < 12; ++i)
        {
            r.Push(1, 4 + i * Sim.Dt, alone.Pos[0], default, 0, true, true, life: 1);
            r.Sample(4.1 + i * Sim.Dt);
            alone.Step();
        }
        Require(r.Fire[1] && r.Boost[1] && !alone.Fire[0] && alone.Target[0] == -1 &&
            alone.Orders.Requests == 0 && alone.Hp[0] == hp, "remote display cannot attack or be targeted");
    }
}
