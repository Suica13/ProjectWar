using System;
using Godot;

namespace ProjectWar.Battle;

// No Godot objects, Variants or callbacks here. A change of seat count replaces
// the roster, not the lifetime of the match or its AI schedule. Pose and audio
// clients never own the simulation buffers.
internal sealed class BattleState : IDisposable
{
    internal readonly BattleThread Worker = new();
    public void Dispose() => Worker.Dispose();
    internal UnitColumns Units { get; private set; } = new(0);
    internal Vector2[] Positions { get; private set; } = [];
    internal Vector2[] Velocities { get; private set; } = [];
    internal double[] Headings { get; private set; } = [];
    internal readonly UnitActionBatch Actions = new();
    internal readonly ObjectivePass Objectives = new();
    internal readonly SupplyPass Supply = new();
    internal readonly WeaponClockBank Weapons = new();
    internal readonly MatchClock Clock = new();
    internal int[] Decisions { get; private set; } = [];
    internal int Ready { get; private set; }
    private readonly Action _select;
    private int _limit;
    private bool _ai;
    internal BattleState() => _select = Select;

    internal void ScheduleDecisions(int limit, bool ai)
    {
        _limit = Math.Clamp(limit, 0, Units.hp.Length);
        _ai = ai;
        Worker.Submit(_select);
    }

    internal void Resize(int count)
    {
        Units = new(count);
        Positions = new Vector2[count];
        Velocities = new Vector2[count];
        Headings = new double[count];
        Decisions = new int[count];
    }

    private void Select()
    {
        Ready = 0;
        int n = Units.hp.Length;
        var (start, count) = Clock.DecisionWindow(n, _limit);
        if (!_ai) return;
        for (int i = 0; i < count; ++i)
        {
            int slot = (start + i) % n;
            if (!Units.is_player[slot] && Units.owner_peer[slot] == 0 && Units.hp[slot] > 0 &&
                Units.Other[slot].parked_by < 0) Decisions[Ready++] = slot;
        }
    }
}
