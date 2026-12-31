using System;
using System.Threading;

namespace Thousand;

internal static class SchedulerChecks
{
    private static void Check(bool result, string why)
    {
        if (!result) throw new InvalidOperationException("Range scheduler: " + why);
    }

    internal static void Run()
    {
        var visits = new int[1000];
        void Visit(int start, int end)
        {
            Check(start >= 0 && start < end && end <= visits.Length, "invalid interval");
            for (int i = start; i < end; ++i) Interlocked.Increment(ref visits[i]);
        }

        foreach (int workers in new[] { 1, 4 })
        {
            using var scheduler = new RangeScheduler(workers);
            for (int k = 0; k < 200; ++k)
            {
                int n = k < 10 ? k : (k * 109) % 1001;
                Array.Clear(visits);
                scheduler.For(n, Visit);
                for (int i = 0; i < visits.Length; ++i)
                    Check(visits[i] == (i < n ? 1 : 0), "missed or overlapping range");
            }

            bool caught = false;
            try
            {
                scheduler.For(1000, (first, last) =>
                {
                    if (last == 1000) throw new ArithmeticException("sample");
                });
            }
            catch (ArithmeticException) { caught = true; }
            Check(caught, "callback exception was lost");
            Array.Clear(visits);
            scheduler.For(visits.Length, Visit);
            Check(Array.TrueForAll(visits, n => n == 1), "scheduler did not recover");

            // Dispose from the last chunk, potentially on a helper. No
            // participant may wait for its own termination inside Dispose.
            Array.Clear(visits);
            scheduler.For(visits.Length, (first, last) =>
            {
                if (last == visits.Length) scheduler.Dispose();
                Visit(first, last);
            });
            Check(Array.TrueForAll(visits, n => n == 1), "partially executed command during shutdown");
            Check(scheduler.StoppedWithin(2000), "helpers did not exit after shutdown");
            bool rejected = false;
            try { scheduler.For(1, Visit); }
            catch (ObjectDisposedException) { rejected = true; }
            Check(rejected, "work accepted after shutdown");
        }

        for (int i = 0; i < 12; ++i)
        {
            using var scheduler = new RangeScheduler(4);
            if (i % 2 == 0) scheduler.For(4, Visit);
            scheduler.Dispose();
            scheduler.Dispose();
            Check(scheduler.StoppedWithin(2000), "idle worker leak");
        }
    }
}
