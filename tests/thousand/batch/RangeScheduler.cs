using System;
using System.Diagnostics;
using System.Runtime.ExceptionServices;
using System.Threading;

namespace Thousand;

/// <summary>
/// One submitting simulation, N-1 sleeping helpers. No per-job task,
/// closure, spin barrier, or wait handle allocation. Commands are synchronous;
/// Dispose marks the queue closed and lets the last in-flight command drain.
/// </summary>
internal sealed class RangeScheduler : IDisposable
{
    private const int Running = 1, Closed = 2;
    private readonly Thread[] threads;
    private readonly AutoResetEvent[] ready;
    private readonly AutoResetEvent done = new(false);
    private readonly int minBlock;
    private volatile bool stopping;
    private int state, count, stride, pending;
    private Action<int,int>? operation;
    private ExceptionDispatchInfo? error;

    internal RangeScheduler(int participants, int minimumBlock = 1)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(minimumBlock);
        if (participants is < 1 or > 16) throw new ArgumentOutOfRangeException(nameof(participants));
        minBlock = minimumBlock;
        ready = new AutoResetEvent[participants - 1];
        threads = new Thread[participants - 1];
        int started = 0;
        try
        {
            for (; started < threads.Length; started++)
            {
                int worker = started;
                ready[worker] = new(false);
                threads[worker] = new Thread(() => Work(worker)) {
                    IsBackground = true, Name = $"Thousand range {worker + 1}"
                };
                threads[worker].Start();
            }
        }
        catch
        {
            if (started < ready.Length) ready[started]?.Dispose();
            Stop(started);
            throw;
        }
    }

    internal void For(int length, Action<int,int> run)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(length);
        ArgumentNullException.ThrowIfNull(run);
        int previous = Interlocked.CompareExchange(ref state, Running, 0);
        if ((previous & Closed) != 0) throw new ObjectDisposedException(nameof(RangeScheduler));
        if (previous != 0) throw new InvalidOperationException("Concurrent or nested range dispatch.");
        try
        {
            if (length == 0) return;
            int n = Math.Min(threads.Length + 1, 1 + (length - 1) / minBlock);
            if (n <= 1) { run(0, length); return; }
            count = length;
            stride = 1 + (length - 1) / n;
            n = 1 + (length - 1) / stride;
            operation = run;
            pending = n;
            for (int j = 0; j < n - 1; j++) ready[j].Set();
            Invoke(0);
            // Only the last helper releases the owner. If the owner is last
            // no wakeup is needed at all.
            if (Interlocked.Decrement(ref pending) != 0) done.WaitOne();
            error?.Throw();
        }
        finally
        {
            operation = null;
            error = null;
            if ((Interlocked.And(ref state, ~Running) & Closed) != 0) Stop(threads.Length);
        }
    }

    private void Invoke(int begin)
    {
        try { operation!(begin, begin + Math.Min(stride, count - begin)); }
        catch (Exception e) { Interlocked.CompareExchange(ref error, ExceptionDispatchInfo.Capture(e), null); }
    }

    private void Work(int worker)
    {
        using var wake = ready[worker];
        while (true)
        {
            wake.WaitOne();
            if (stopping) return;
            Invoke((worker + 1) * stride);
            if (Interlocked.Decrement(ref pending) == 0) done.Set();
        }
    }

    public void Dispose()
    {
        if (Interlocked.Or(ref state, Closed) == 0) Stop(threads.Length);
    }

    private void Stop(int started)
    {
        stopping = true;
        for (int i = 0; i < started; i++) ready[i].Set();
        done.Dispose();
    }

    // Test-only bounded join. Dispose itself never waits on a worker,
    // and is safe even when requested by a worker inside its callback.
    internal bool StoppedWithin(int milliseconds)
    {
        var timer = Stopwatch.StartNew();
        foreach (var thread in threads)
            if (!thread.Join((int)Math.Max(0, milliseconds - timer.ElapsedMilliseconds))) return false;
        return true;
    }
}
