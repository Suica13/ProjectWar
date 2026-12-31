using System;
using System.Numerics;

namespace Thousand;

internal static class ProjectileChecks
{
    private static void Expect(bool ok, string label)
    {
        if (!ok) throw new InvalidOperationException("Projectiles: " + label);
    }

    private static Sim Make()
    {
        var s = new Sim(4);
        var gun = Sim.Default with
        {
            Muzzle = 0f, Spread = 0f, Range = 600f, BulletSpeed = 6000f,
            Damage = 100f, Impact = 250f
        };
        for (int i = 0; i < 4; ++i)
        {
            s.Equip(i, gun, 30, 5);
            s.Team[i] = i < 2 ? 0 : 1;
            s.Facing[i] = i < 2 ? 0 : MathF.PI;
            s.Pos[i] = new Vector2(i * 20, 0);
            s.Hp[i] = 5000f;
        }
        s.Grid.Rebuild(s.Pos);
        s.Shot[0] = true;
        return s;
    }

    internal static void Run()
    {
        var s = Make();
        var p = s.Projectiles;
        p.Step();
        Expect(p.Hits == 1 && p.Fired == 1 && p.Count == 0 && p.Victim(0) == 2 &&
            p.Attacker(0) == 0 && s.Hp[2] == 4900 && s.Dp[2] == 250 &&
            MathF.Abs(p.ImpactPosition(0).X - 35) < 0.001f, "swept nearest and friendly pass-through");
        p.Step();
        p.Step();
        Expect(s.Stun[2] == 1 && s.Dp[2] == 750, "daze");
        p.Step();
        Expect(s.Stun[2] == 2 && s.Dp[2] == 1000, "knockdown upgrade");
        s.Stun[2] = 0;
        p.Step();
        Expect(s.Dp[2] == 0 && s.Hp[2] == 4500, "protection affects DP only");
        s.Shot[0] = false;
        for (int i = 0; i < 179; ++i) p.Step();
        s.Shot[0] = true;
        p.Step();
        Expect(s.Dp[2] == 250, "protection ends");
        s.Shot[0] = false;
        for (int i = 0; i < 180; ++i) p.Step();
        Expect(s.Dp[2] < 250 && s.Dp[2] > 240, "recovery delay");

        s = Make();
        p = s.Projectiles;
        s.Shot[1] = true;
        s.Hp[2] = 80;
        p.Step();
        Expect(s.Hp[2] == 0 && p.ImpactCount == 2 && p.Attacker(0) == 1 &&
            p.Victim(0) == 2 && p.Attacker(1) == 0 && p.Victim(1) == 3, "re-query after lethal hit");

        s = Make();
        p = s.Projectiles;
        s.Pos[2] = s.Pos[3] = new Vector2(40,5);
        s.Grid.Rebuild(s.Pos);
        p.Step();
        Expect(p.ImpactCount == 1 && p.Victim(0) == 2, "tangent and deterministic tie");
        s.Pos[2] = Vector2.Zero;
        s.Grid.Rebuild(s.Pos);
        p.Step();
        Expect(p.ImpactPosition(0) == Vector2.Zero, "muzzle inside hull");

        s = Make();
        p = s.Projectiles;
        s.Specs[0] = s.Specs[0] with { Range = 34f };
        p.Step();
        Expect(p.Hits == 0 && p.Count == 0, "range clipped before target");
        s.Specs[0] = s.Specs[0] with { Range = 600f, BulletSpeed = 600f };
        s.Specs[1] = s.Specs[0];
        s.Shot[1] = true;
        p.Step();
        p.Step();
        Expect(p.Count == 3 && p.Attacker(0) == 1 && p.Position(1).X < p.Position(0).X &&
            p.Position(0).X < p.Position(2).X, "stable pool compaction");

        s = Make();
        p = s.Projectiles;
        p.EquipInfantry(2, true);
        p.EquipInfantry(3, false);
        Expect(p.Shield[2] == 8000 && p.Shield[3] == 0, "infantry equipment");
        p.Step();
        Expect(!p.ShieldHit(0) && s.Hp[2] == 4952 && s.Dp[2] == 205f,
            "front hull through open lane, percent then flat");
        s.Facing[2] = 0;
        p.Step();
        Expect(!p.ShieldHit(0) && s.Hp[2] == 4893 && s.Dp[2] == 463.125f,
            "rear damage and DP multiplier");

        // Both initial rays see the left shield. After it breaks the other
        // ray must be recomputed to reach the unit behind it in this tick.
        s = Make();
        p = s.Projectiles;
        p.EquipInfantry(2, true);
        p.Shield[2] = 50;
        s.Pos[0] = s.Pos[1] = new Vector2(-30,0);
        s.Pos[2] = new Vector2(40,-44.2f);
        s.Grid.Rebuild(s.Pos);
        s.Shot[1] = true;
        p.Step();
        Expect(p.ImpactCount == 2 && p.ShieldHit(0) && p.ShieldBreak(0) && p.Victim(0) == 2 &&
            p.Shield[2] == 0 && s.Hp[2] == 4967 && s.Dp[2] == 0, "shield spill without DP");
        Expect(!p.ShieldHit(1) && p.Victim(1) == 3 && s.Hp[3] == 4900, "same-volley shield break");

        using var crowd = new Sim(500, 2);
        Array.Fill(crowd.Team, 0);
        Array.Fill(crowd.Shot, true);
        for (int i = 0; i < 17; ++i) crowd.Projectiles.Step();
        Expect(crowd.Projectiles.Count == 8500 && crowd.Projectiles.Capacity >= 8500 &&
            crowd.Projectiles.Fired == 8500 && crowd.Projectiles.Dropped == 0, "grow parallel volley");
        Array.Fill(crowd.Shot, false);
        for (int i = 0; i < 60; ++i) crowd.Projectiles.Step();
        Expect(crowd.Projectiles.Count == 0 && crowd.Projectiles.Hits == 0, "all expired slots released");
    }
}
