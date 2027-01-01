using System;
using System.Runtime.ExceptionServices;
using System.Threading;

namespace ProjectWar.Battle;

/// <summary>Serial executor for a battle. One producer, one outstanding batch.
/// The simulation owns the submitted buffers until Join. Nothing on the consumer
/// side may call the scene tree, marshal Variants or touch the render server.</summary>
internal sealed class BattleThread : IDisposable
{
    private readonly object _gate = new();
    private Thread? _thread;
    internal bool Active => _thread != null;
    private volatile Action? _next;
    private ExceptionDispatchInfo? _failure;
    private bool _pending, _stopping;
    private long _batches;
    internal long Batches => Interlocked.Read(ref _batches);

    internal void Start()
    {
        if (_thread != null) return;
        _stopping = false;
        _thread = new Thread(Consume) { Name = "ProjectWar simulation", IsBackground = true };
        _thread.Start();
    }

    internal void Run(Action job)
    {
        if (_thread == null || Thread.CurrentThread == _thread) { job(); return; }
        Submit(job);
        Join();
    }

    internal void Submit(Action job)
    {
        if (_thread == null || Thread.CurrentThread == _thread) { job(); return; }
        lock (_gate)
        {
            if (_pending || _stopping) throw new InvalidOperationException("Simulation buffers in use");
            _pending = true;
            _next = job;
            Monitor.Pulse(_gate);
        }
    }

    internal void Join()
    {
        if (_thread == null || Thread.CurrentThread == _thread) return;
        if (!_pending) return;
        // A short burst of adjacent phases should not deschedule both
        // threads twice per boundary. Sleep on the monitor between frames.
        SpinForTransition(true);
        ExceptionDispatchInfo? error;
        lock (_gate)
        {
            while (_next != null) Monitor.Wait(_gate);
            _pending = false;
            error = _failure;
            _failure = null;
        }
        error?.Throw();
    }

    private void SpinForTransition(bool busy)
    {
        SpinWait delay = default;
        while ((_next != null) == busy && !delay.NextSpinWillYield) delay.SpinOnce();
    }

    private void Consume()
    {
        for (;;)
        {
            Action job;
            SpinForTransition(false);
            lock (_gate)
            {
                while (!_stopping && _next == null) Monitor.Wait(_gate);
                if (_next == null) return;
                job = _next;
            }
            try { job(); }
            catch (Exception error) { _failure = ExceptionDispatchInfo.Capture(error); }
            finally
            {
                Interlocked.Increment(ref _batches);
                lock (_gate)
                {
                    _next = null;
                    Monitor.PulseAll(_gate);
                }
            }
        }
    }

    public void Dispose()
    {
        if (_thread == null) return;
        try { Join(); }
        finally
        {
            lock (_gate) { _stopping = true; Monitor.PulseAll(_gate); }
            _thread.Join();
            _thread = null;
        }
    }
}
