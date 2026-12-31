using System;
using System.Numerics;

namespace Thousand;

internal static class MovementChecks
{
    private static void Check(bool ok, string issue)
    {
        if (!ok) throw new InvalidOperationException("Movement: " + issue);
    }

    // Isolate movement from weapon/AI side effects while retaining the
    // production column swap and grid update order of the test harness.
    private static void Move(Sim s)
    {
        s.Movement.Step();
        (s.Pos, s.NextPos) = (s.NextPos, s.Pos);
        (s.Vel, s.NextVel) = (s.NextVel, s.Vel);
        s.Grid.Rebuild(s.Pos);
    }

    internal static void Run()
    {
        var walker = new Sim(1);
        walker.Pos[0] = Vector2.Zero;
        walker.Grid.Rebuild(walker.Pos);
        walker.Aim[0] = Vector2.UnitY;
        walker.Move[0] = Vector2.UnitX;
        Move(walker);
        Check(MathF.Abs(walker.Facing[0] - walker.Specs[0].Turn * Sim.Dt) < 1e-5f, "turn limit");
        float speed = walker.Vel[0].X;
        Check(speed > 0 && speed < walker.Specs[0].Walk, "acceleration");
        walker.Move[0] = Vector2.Zero;
        walker.Facing[0] = MathF.PI - 0.01f;
        walker.Aim[0] = new Vector2(-1, -0.01f);
        Move(walker);
        Check(walker.Facing[0] < -3 && walker.Vel[0].X > 0 && walker.Vel[0].X < speed, "seam turn and braking");
        walker.Boost[0] = true;
        Move(walker);
        Check(walker.Movement.Boosting[0] && walker.Vel[0].X < 0 && walker.Fuel[0] < walker.Specs[0].FuelMax, "ignition");
        walker.Fuel[0] = 0.01f;
        Move(walker);
        Check(!walker.Movement.Boosting[0] && walker.Movement.Overheated[0] &&
            walker.Movement.OverheatEvents == 1 && walker.Fuel[0] == 0, "exhaustion");
        walker.Boost[0] = false;
        for (int tick = 0; tick < 300; tick++) Move(walker);
        Check(walker.Fuel[0] == walker.Specs[0].FuelMax && !walker.Movement.Overheated[0], "recovery");
        walker.Pos[0] = walker.Max;
        walker.Grid.Rebuild(walker.Pos);
        walker.Vel[0] = new Vector2(40, 40);
        Move(walker);
        Check(walker.Pos[0] == walker.Max && walker.Vel[0] == Vector2.Zero, "boundary");

        var pair = new Sim(2);
        pair.Pos[0] = pair.Pos[1] = Vector2.Zero;
        pair.Grid.Rebuild(pair.Pos);
        Move(pair);
        Check(pair.Pos[0].LengthSquared() > 0 && pair.Pos[0] == -pair.Pos[1] &&
            pair.Movement.Contacts == 1, "coincident pair separation");
        pair.Pos[0] = new Vector2(-17.5f, 0);
        pair.Pos[1] = -pair.Pos[0];
        pair.Vel[0] = new Vector2(120, 20);
        pair.Vel[1] = new Vector2(-120, 20);
        pair.Grid.Rebuild(pair.Pos);
        Move(pair);
        Check(pair.Movement.Contacts == 2 && pair.Vel[0].Y > 0 && pair.Vel[1].Y > 0 &&
            MathF.Abs(pair.Vel[0].X) < 0.001f && Vector2.Distance(pair.Pos[0], pair.Pos[1]) >= 33.999f, "closing contact");
        pair.Hp[1] = 0;
        pair.Pos[0] = pair.Pos[1];
        pair.Grid.Rebuild(pair.Pos);
        Move(pair);
        Check(pair.Movement.Contacts == 2 && pair.Vel[1] == Vector2.Zero, "dead body excluded");

        var solo = new Sim(400);
        using var parallel = new Sim(400, 4) { ParallelThreshold = 1 };
        for (int i = 0; i < solo.Count; i++)
        {
            solo.Pos[i] *= 0.36f;
            parallel.Pos[i] = solo.Pos[i];
            solo.Move[i] = parallel.Move[i] = solo.Aim[i];
            solo.Boost[i] = parallel.Boost[i] = i % 3 == 0;
        }
        solo.Grid.Rebuild(solo.Pos);
        parallel.Grid.Rebuild(parallel.Pos);
        for (int tick = 0; tick < 15; tick++)
        {
            Move(solo);
            Move(parallel);
            for (int i = 0; i < solo.Count; i++)
                Check(solo.Pos[i] == parallel.Pos[i] && solo.Vel[i] == parallel.Vel[i] &&
                    solo.Facing[i] == parallel.Facing[i] && solo.Fuel[i] == parallel.Fuel[i],
                    "serial/parallel mismatch");
        }
        Check(solo.Movement.Contacts > 0 && solo.Movement.Contacts == parallel.Movement.Contacts &&
            solo.Movement.BoostTicks == parallel.Movement.BoostTicks, "parallel counters");
    }
}
