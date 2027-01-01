using System;

namespace ProjectWar.Battle;

// Values here have no display rounding. The ledger carries fractional income,
// partial repair grants and HQ losses through changes of host.
internal static class MatchRules
{
    private static int Round(double value) => (int)Math.Round(value, MidpointRounding.AwayFromZero);
    internal readonly record struct Settlement(int Opening, int Bonus, int Total);
    internal static Settlement Settle(double grant, double bonus, double income, double spent,
        double joined, double elapsed)
    {
        double share = joined < 0 ? 1 : Math.Clamp((elapsed - joined) / Math.Max(0.001, elapsed), 0, 1);
        int initial = Round(grant * share), reward = Round(bonus * share);
        return new(initial, reward, Math.Max(0, initial + Round(income - spent) + reward));
    }

    internal static (int Points, double Remainder) Repair(double previous, double amount)
    {
        double total = previous + amount;
        int steps = (int)Math.Floor(total / 10000);
        return (steps * 50, total - steps * 10000);
    }

    private static int Percent(double value, double maximum) => (int)Math.Floor(value / maximum * 100 + 1e-7);
    internal static (double Total, int Points) BaseDamage(double maximum, double previous, double damage)
    {
        double total = Math.Min(maximum, previous + damage);
        return (total, 50 * (Percent(total, maximum) - Percent(previous, maximum)));
    }

    internal static (int Remaining, double Fraction) Gauge(double share, double fraction, double previous, int remaining)
    {
        double debit = share * fraction + previous;
        int whole = (int)Math.Floor(debit + 1e-7);
        return (Math.Max(0, remaining - whole), Math.Max(0, debit - whole));
    }

    internal static bool AssistedBase(double damage, double capacity) => damage + 1e-7 >= capacity * 0.1;
    internal const int BaseBonus = 1000;
    internal const int Capture = 1000;
    internal const int Kill = 2;
    internal const int Sortie = 4;
}
