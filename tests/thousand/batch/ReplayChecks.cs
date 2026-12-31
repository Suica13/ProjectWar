using System;
using System.Collections.Generic;
using System.Numerics;
using System.Text.Json;

namespace Thousand;

// Fixed-tick network impairment test. All peers see the same complete frames;
// this measures presentation error, not wire size or transport throughput.
internal static class ReplayChecks
{
    private const int Count = 1000, Ticks = 480, Warm = 60, History = 64, Seed = 75193;
    private const int Cut = 210, Resume = 246, Pilot = 42;

    private static void Check(bool condition, string reason)
    {
        if (!condition) throw new InvalidOperationException("Replica replay: " + reason);
    }

    private sealed class Frame
    {
        internal readonly Vector2[] Pos = new Vector2[Count], Vel = new Vector2[Count];
        internal readonly float[] Facing = new float[Count];
        internal readonly bool[] Fire = new bool[Count], Boost = new bool[Count], Alive = new bool[Count];
        internal int Stamp;

        internal void Save(Sim s, int tick)
        {
            Stamp = tick;
            s.Pos.CopyTo(Pos, 0);
            s.Vel.CopyTo(Vel, 0);
            s.Facing.CopyTo(Facing, 0);
            s.Fire.CopyTo(Fire, 0);
            s.Movement.Boosting.CopyTo(Boost, 0);
            for (int i = 0; i < Count; ++i) Alive[i] = s.Hp[i] > 0;
        }
    }

    private sealed class Trial
    {
        private readonly Replica _view;
        private readonly int _delay, _hz;
        private readonly List<(int Arrival, int Stamp)> _queue = new();
        private readonly float[] _error = new float[Count * (Ticks - Warm)];
        private readonly float[] _current = new float[Count * (Ticks - Warm)];
        private readonly float[] _angle = new float[Count * (Ticks - Warm)];
        private int _next, _lost, _blackout, _late, _latest = -1, _stale, _n;
        private bool _froze, _recovered;

        internal Trial(int hz, int delay)
        {
            _hz = hz;
            _delay = delay;
            _view = new Replica(Count, delay / 60.0, .1);
            // Each buffer length at the same snapshot rate gets identical packets.
            var random = new Random(Seed + hz);
            for (int t = 0; t < Ticks; t += 60 / hz)
            {
                if (t >= Cut && t < Resume) { ++_blackout; continue; }
                if (t == Resume || t == 0) { _queue.Add((t + 3, t)); continue; }
                if (random.Next(10) == 0) { ++_lost; continue; }
                // 33–117 ms one-way, with occasional extra delays causing reordering.
                int lag = random.Next(2, 8) + (random.Next(8) == 0 ? 10 : 0);
                _queue.Add((t + lag, t));
            }
            _queue.Sort();
        }

        internal void Step(Frame[] ring, int t)
        {
            while (_next < _queue.Count && _queue[_next].Arrival <= t)
            {
                int stamp = _queue[_next++].Stamp;
                var data = ring[stamp % History];
                Check(stamp == data.Stamp, "expired history entry");
                bool fresh = stamp > _latest;
                for (int i = 0; i < Count; ++i)
                {
                    bool ok = _view.Push(i, stamp / 60.0, data.Pos[i], data.Vel[i], data.Facing[i],
                        data.Fire[i], data.Boost[i], data.Alive[i]);
                    Check(ok == fresh, "out-of-order data accepted");
                }
                if (fresh) _latest = stamp;
                else ++_late;
            }
            _view.Sample(t / 60.0);
            if (t < Warm) return;
            var expected = ring[(t - _delay) % History];
            var current = ring[t % History];
            for (int i = 0; i < Count; ++i)
            {
                Check(_view.Valid[i] && _view.Alive[i], "snapshot missing after warmup");
                if (_view.Stale[i])
                {
                    ++_stale;
                    Check(!_view.Fire[i] && !_view.Boost[i] && _view.Vel[i] == default, "stale effects");
                }
                float diff = MathF.Abs(_view.Facing[i] - expected.Facing[i]);
                _angle[_n] = MathF.Min(diff, MathF.Tau - diff) * (180f / MathF.PI);
                _error[_n] = Vector2.Distance(_view.Pos[i], expected.Pos[i]);
                _current[_n] = Vector2.Distance(_view.Pos[i], current.Pos[i]);
                Check(float.IsFinite(_error[_n] + _current[_n] + _angle[_n]), "invalid reconstructed pose");
                ++_n;
            }
            if (t == Resume - 1)
            {
                var prior = ring[_latest % History];
                for (int i = 0; i < Count; ++i)
                    Check(_view.Stale[i] && Vector2.DistanceSquared(_view.Pos[i], prior.Pos[i] + prior.Vel[i] * .1f) < .000001f,
                        "loss must cap drift at 100 ms");
                _froze = true;
            }
            if (t == Resume + _delay)
            {
                for (int i = 0; i < Count; ++i)
                    Check(!_view.Stale[i] && Vector2.DistanceSquared(_view.Pos[i], expected.Pos[i]) < .000001f &&
                        _view.Fire[i] == expected.Fire[i] && _view.Boost[i] == expected.Boost[i], "snapshot recovery");
                _recovered = true;
            }
        }

        internal object Finish()
        {
            Check(_froze && _recovered && _lost > 0 && _late > 0 && _n == _error.Length, "missing impairment coverage");
            Check(_view.Rejected == (long)_late * Count && _view.Accepted == (long)(_next - _late) * Count, "packet accounting");
            Array.Sort(_error);
            Array.Sort(_angle);
            Array.Sort(_current);
            double At(float[] rows, int pct) => Math.Round(rows[(_n * pct - 1) / 100], 3);
            return new
            {
                hz = _hz, bufferMs = 1000 * _delay / 60, samples = _n,
                received = _next, lost = _lost, blackout = _blackout, outOfOrder = _late,
                stalePct = Math.Round(100.0 * _stale / _n, 2),
                errorP50 = At(_error, 50), errorP95 = At(_error, 95), errorP99 = At(_error, 99),
                currentP95 = At(_current, 95), angleP95Deg = At(_angle, 95)
            };
        }
    }

    // Transfer slot 42 to local input while disconnected and back to AI
    // after fresh data arrives. Both authoritative worlds get the same input.
    private static void Drive(Sim s, int t)
    {
        bool manual = t >= Resume - 4 && t < 360;
        s.Manual[Pilot] = manual;
        if (manual)
        {
            s.Target[Pilot] = -1;
            s.Aim[Pilot] = Vector2.UnitX;
            s.Move[Pilot] = Vector2.UnitY;
            s.Boost[Pilot] = t < 300;
            s.Fire[Pilot] = true;
        }
        s.Step();
        if (manual)
            Check(s.Target[Pilot] == -1 && s.Aim[Pilot] == Vector2.UnitX && s.Move[Pilot] == Vector2.UnitY &&
                s.Fire[Pilot] && s.Boost[Pilot] == (t < 300), "lost manual command");
    }

    private static bool Same(Sim a, Sim b) =>
        a.Pos.AsSpan().SequenceEqual(b.Pos) && a.Vel.AsSpan().SequenceEqual(b.Vel) &&
        a.Facing.AsSpan().SequenceEqual(b.Facing) && a.Target.AsSpan().SequenceEqual(b.Target) &&
        a.Aim.AsSpan().SequenceEqual(b.Aim) && a.Move.AsSpan().SequenceEqual(b.Move) &&
        a.Fire.AsSpan().SequenceEqual(b.Fire) && a.Boost.AsSpan().SequenceEqual(b.Boost) &&
        a.Shot.AsSpan().SequenceEqual(b.Shot) && a.Hp.AsSpan().SequenceEqual(b.Hp) &&
        a.Dp.AsSpan().SequenceEqual(b.Dp) && a.Stun.AsSpan().SequenceEqual(b.Stun) &&
        a.Fuel.AsSpan().SequenceEqual(b.Fuel) && a.Ammo.AsSpan().SequenceEqual(b.Ammo) &&
        a.Reserve.AsSpan().SequenceEqual(b.Reserve) && a.Cooldown.AsSpan().SequenceEqual(b.Cooldown) &&
        a.Reload.AsSpan().SequenceEqual(b.Reload) && a.Projectiles.Fired == b.Projectiles.Fired &&
        a.Projectiles.Count == b.Projectiles.Count && a.Projectiles.Hits == b.Projectiles.Hits &&
        a.Orders.Decisions == b.Orders.Decisions;

    internal static void Run()
    {
        var control = new Sim(Count);
        var source = new Sim(Count);
        source.EquipTraining();
        control.EquipTraining();
        var frames = new Frame[History];
        for (int i = 0; i < History; ++i) frames[i] = new Frame();
        Trial[] trials = [new(10, 6), new(10, 9), new(20, 6), new(20, 9)];
        bool resumed = false;
        for (int t = 0; t < Ticks; ++t)
        {
            Drive(control, t);
            Drive(source, t);
            frames[t % History].Save(source, t);
            foreach (var trial in trials) trial.Step(frames, t);
            Check(Same(control, source), "presentation altered authoritative state");
            if (t >= 360 && source.Target[Pilot] >= 0) resumed = true;
        }
        Check(resumed && source.Projectiles.Hits > 0, "AI control or live hits did not resume");
        Console.WriteLine(JsonSerializer.Serialize(new
        {
            replay = Count, ticks = Ticks, seed = Seed, blackoutMs = (Resume - Cut) * 1000 / 60,
            localParity = true, controlRestored = resumed, runs = Array.ConvertAll(trials, trial => trial.Finish())
        }));
    }
}
