using System;

namespace ProjectWar.Battle;

// Host migration restores clocks through the same properties as local games.
// Fractional decision credit is kept across changes to roster size and AI limits.
internal sealed class MatchClock
{
    internal double Elapsed;
    internal double Remaining = 300;
    internal double ObjectiveClock;
    private long _next;
    private double _credit;

    internal void CopyFrom(MatchClock other)
    {
        Elapsed = other.Elapsed;
        Remaining = other.Remaining;
        ObjectiveClock = other.ObjectiveClock;
        _next = other._next;
        _credit = other._credit;
    }

    internal (int Start, int Count) DecisionWindow(int size, int limit)
    {
        if (size == 0) return default;
        _credit += Math.Min(limit, (size + 3) / 4) * 0.8;
        int count = (int)_credit;
        _credit -= count;
        int start = (int)(_next % size);
        _next += count;
        return (start, count);
    }

    internal double ObjectivePulse(double delta)
    {
        ObjectiveClock += delta;
        if (ObjectiveClock < 0.1) return 0;
        double due = ObjectiveClock;
        ObjectiveClock = 0;
        return due;
    }
}
