using System;
using System.Diagnostics;
using System.Runtime.ExceptionServices;
using System.Threading;

namespace ProjectWar.Battle;

// One producer (the scene thread), at most one outstanding batch. A worker
// can claim the range while the scene does independent work. If the pool is
// busy the scene takes it back at the first read, without waiting in a queue.
// The queued callback carries no frame data and may service a later dispatch.
internal sealed class BattleWork(Action compute) : IThreadPoolWorkItem
{
    internal static readonly bool Available = System.Environment.ProcessorCount >= 4;
    private readonly object _gate = new();
    private bool _queued, _claimed, _done;
    private ExceptionDispatchInfo? _failure;
    private long _ran, _inline, _duration, _wait;
    internal bool Pending { get; private set; }

    // Read by the scene thread between frames. Times are cumulative ms.
    internal double[] Statistics() => [_ran, _inline, _duration * 1e3 / Stopwatch.Frequency,
                                       _wait * 1e3 / Stopwatch.Frequency];

    internal void Start()
    {
        lock (_gate)
        {
            if (Pending) throw new InvalidOperationException("Previous battle batch still in use");
            _done = _claimed = false;
            Pending = true;
            if (!_queued) _queued = ThreadPool.UnsafeQueueUserWorkItem(this, preferLocal: false);
        }
    }

    void IThreadPoolWorkItem.Execute()
    {
        lock (_gate)
        {
            _queued = false;
            if (!Pending || _claimed) return;
            _claimed = true;
        }
        long start = Stopwatch.GetTimestamp();
        try { compute(); }
        catch (Exception error) { _failure = ExceptionDispatchInfo.Capture(error); }
        finally
        {
            long elapsed = Stopwatch.GetTimestamp() - start;
            lock (_gate)
            {
                ++_ran;
                _duration += elapsed;
                _done = true;
                Monitor.Pulse(_gate);
            }
        }
    }

    internal void Finish()
    {
        if (!Pending) return;
        lock (_gate)
        {
            if (_claimed)
            {
                if (!_done)
                {
                    long start = Stopwatch.GetTimestamp();
                    while (!_done) Monitor.Wait(_gate);
                    _wait += Stopwatch.GetTimestamp() - start;
                }
                Pending = false;
                var error = _failure;
                _failure = null;
                error?.Throw();
                return;
            }
            Pending = false;
            ++_inline;
        }
        compute();
    }
}
