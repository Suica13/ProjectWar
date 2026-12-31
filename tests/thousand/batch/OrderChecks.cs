using System;
using System.Numerics;

namespace Thousand;

internal static class OrderChecks
{
    private static void Require(bool condition, string reason)
    {
        if (!condition) throw new InvalidOperationException("Orders: " + reason);
    }

    internal static void Run()
    {
        var sim = new Sim(2);
        sim.Manual[0] = true;
        sim.Fire[0] = sim.Boost[0] = true;
        sim.Move[0] = Vector2.UnitY;
        sim.Aim[0] = -Vector2.UnitY;
        sim.Target[0] = -1;
        for (int n = 0; n < 10; ++n)
        {
            sim.Tick = n;
            sim.Orders.Think();
        }
        Require(sim.Orders.Decisions == 2 && sim.Target[1] == 0 && sim.Fire[1],
            "one AI decision every five ticks");
        Require(sim.Aim[0] == -Vector2.UnitY && sim.Move[0] == Vector2.UnitY &&
            sim.Target[0] == -1 && sim.Fire[0] && sim.Boost[0], "manual input ownership");
        sim.Facing[1] = 0;
        sim.Orders.Trigger();
        Require(sim.Shot[0] && !sim.Shot[1], "manual free fire and AI facing gate");
        sim.Facing[1] = MathF.PI;
        sim.Fire[0] = false;
        sim.Orders.Trigger();
        Require(!sim.Shot[0] && sim.Shot[1], "single-step requests and AI facing");
        sim.Tick = 11;
        sim.Hp[0] = 0;
        sim.Orders.Think();
        Require(sim.Target[1] == -1 && !sim.Fire[1], "clear dead target");

        var auto = new Sim(1);
        auto.Equip(0, Sim.Default with { Magazine = 3, Rate = Sim.Dt * 2.5f, ReloadTime = 2 * Sim.Dt }, 2, 17);
        auto.Manual[0] = auto.Fire[0] = true;
        for (int n = 0; n < 16; ++n)
        {
            auto.Orders.Trigger();
            Require(auto.Shot[0] == (n is 0 or 3 or 5 or 8 or 10), $"fractional cadence at {n}");
        }
        Require(auto.Orders.Requests == 5 && auto.Orders.Reloads == 1 &&
            auto.Ammo[0] == 0 && auto.Reserve[0] == 0, "partial reload and no ammo creation");

        var burst = new Sim(1);
        burst.Equip(0, Sim.Default with { Burst = 3, Rate = 0.5f, Spacing = 0.125f }, 0, 17);
        burst.Manual[0] = true;
        for (int n = 0; n < 50; ++n)
        {
            burst.Fire[0] = n is 0 or 30;
            burst.Stun[0] = n == 32 ? 0.5f : 0;
            burst.Orders.Trigger();
            Require(burst.Shot[0] == (n is 0 or 8 or 15 or 30), $"salvo continuation or stun at {n}");
        }
    }
}
