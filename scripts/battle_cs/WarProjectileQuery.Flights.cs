using Godot;
using System;

namespace ProjectWar.Battle;

// Active shots stay in dense chronological rows between steps. A changed
// roster carries only the old row ids and the initial values of new shots.
// Events are consumed newest first. An impact callback can change the very
// next query, so never trace across an uncommitted damage event.
public partial class WarProjectileQuery
{
    private struct Round
    {
        internal Vector2 Start, Direction, TrailAnchor;
        internal double TrailOffset;
        internal bool Joined;
        internal int Tracer;
        internal long Generation;
        internal double Speed, Life, Remaining, Age, Trail, Elevation, Initial, Descent;
        internal int Team;
        internal bool Active, Plain, Space, Ghost, Reused;
    }

    // Stable slot ids keep presentation references valid even when a row
    // disappears in the middle of the firing order. No round struct moves.
    private Round[] _live = [];
    private WarUnitState?[] _shooters = [];
    private int[] _free = [], _order = [];
    private int _count, _freeCount;
    private int _ordered, _appending;
    private bool _holes;
    public long incremental_orders { get; private set; }
    private const int Stride = 7;
    private double[] _published = [];
    private readonly double[] _one = new double[Stride + 2], _impact = new double[Stride + 3];
    private readonly double[] _singleMove = new double[5], _singleStop = new double[1];
    private WarTrailBuffer? _trails;
    private Rect2 _trailView;
    public long flight_seeds { get; private set; }
    public long elevated_seeds { get; private set; }
    public long shield_stops { get; private set; }
    public long wall_stops { get; private set; }
    public long exact_stops { get; private set; }
    public long pool_misses { get; private set; }
    public long traced_segments { get; private set; }

    public void sample_trails(WarTrailBuffer? trails, Rect2 viewport)
    {
        _trails = trails;
        _trailView = viewport;
    }

    public long batched_segments { get; private set; }
    public long reused_segments { get; private set; }
    public long order_changes { get; private set; }
    public long flight_publications { get; private set; }
    public long direct_events { get; private set; }
    public long range_events { get; private set; }
    public Vector2 event_origin { get; private set; }
    public Node2D? event_victim { get; private set; }

    public bool bind_flight_surface(WarBattleSimulation world, Godot.Collections.Dictionary map,
        GodotObject? relief, double shallow, double highAir)
    {
        _frame.Surface = world.Surface ??= new BattleSurface(map, relief, shallow, highAir);
        return !_frame.Surface.HasRelief && !_frame.Surface.HasWater;
    }

    public double projectile_height(Vector2 at) => _frame.Height(at);

    internal long FlightGeneration(int index) =>
        (uint)index < (uint)_count ? _live[index].Generation : 0;

    internal bool ReadThreat(int index, long generation, out WarThreatField.Flight result)
    {
        var shooter = _shooters[index];
        ref readonly var shot = ref _live[index];
        if (!shot.Active || shot.Generation != generation || shooter == null ||
            !IsInstanceValid(shooter.Body))
        {
            result = default;
            return false;
        }
        result = new(shot.Start, shot.Direction, shot.Direction * (float)shot.Speed,
            0, shot.Life, shooter.team);
        return true;
    }

    public int seed_flight(Vector2 position, Vector2 direction, double speed,
        double life, double remaining, WarUnitState? shooter, double age, double trail,
        double elevation, bool space, bool plain, bool ghost, int tracer, double initial, double descent,
        Vector2 anchor, double offset, bool joined)
    {
        ++flight_seeds;
        if (initial > 1) ++elevated_seeds;
        int row = _freeCount > 0 ? _free[--_freeCount] : _count++;
        if (row == _live.Length)
        {
            int capacity = Math.Max(32, row * 2);
            Array.Resize(ref _live, capacity);
            Array.Resize(ref _shooters, capacity);
            Array.Resize(ref _free, capacity);
        }
        _shooters[row] = shooter;
        _live[row] = new Round
        {
            Generation = flight_seeds, Active = true, Start = position, Direction = direction, Speed = speed, Life = life,
            Remaining = remaining, Team = shooter?.team ?? 0, Age = age, Trail = trail, Elevation = elevation,
            Space = space, Plain = plain, Ghost = ghost, Tracer = tracer, Initial = initial, Descent = descent,
            TrailAnchor = anchor, TrailOffset = offset, Joined = joined
        };
        if (_appending > 0) Append(row);
        return row;
    }

    // Hits retire in reverse chronological order. At the next tick filter
    // the dead handles once, before any of their slots can be reused. Only
    // new rounds need registration. A snapshot rewrite instead supplies a
    // complete order_flights list to preserve authoritative playback order.
    private void Compact()
    {
        if (!_holes) return;
        _holes = false;
        int to = 0;
        for (int i = 0; i < _ordered; ++i)
        {
            int row = _order[i];
            if (row < 0 || _live[row].Active) _order[to++] = row;
        }
        _ordered = to;
    }

    public void append_flights(int added)
    {
        Compact();
        if (_order.Length < _ordered + added)
            Array.Resize(ref _order, Math.Max(_ordered + added, Math.Max(32, _order.Length * 2)));
        _appending = added;
        ++incremental_orders;
    }

    private void Append(int row)
    {
        _order[_ordered++] = row;
        --_appending;
    }

    public void append_special() => Append(-2);

    public void order_flights(int[] order)
    {
        _order = order;
        _holes = false;
        _ordered = order.Length;
        _appending = 0;
        ++order_changes;
    }

    private static void Store(in Round r, Span<double> row)
    {
        row[0] = r.Start.X;
        row[1] = r.Start.Y;
        row[2] = r.Life;
        row[3] = r.Remaining;
        row[4] = r.Age;
        row[5] = r.Trail;
        row[6] = r.Elevation;
    }

    // One lazy mirror for presentation, network and AI consumers, regardless
    // of how many consumers read the same round. No mirror on simulation-only ticks.
    public double[] flight_view()
    {
        int length = _count * Stride;
        if (_published.Length < length) _published = new double[Math.Max(_published.Length * 2, length)];
        for (int i = 0; i < _count; i++) Store(in _live[i], _published.AsSpan(i * Stride, Stride));
        ++flight_publications;
        return _published;
    }

    public double[] take_flight(int index)
    {
        // Preserve the last visible endpoint across interception or a switch
        // to the precise terrain test. The normal view stays seven columns.
        _one[Stride] = _live[index].TrailAnchor.X;
        _one[Stride + 1] = _live[index].TrailAnchor.Y;
        return Release(index, _one);
    }

    // After an ordered contact the script needs the final state, its source
    // point and the shield flag together. These values are read before any
    // nested damage callbacks can advance the next round.
    public double[] take_impact(int index)
    {
        _impact[Stride] = event_origin.X;
        _impact[Stride + 1] = event_origin.Y;
        _impact[Stride + 2] = event_victim != null && event_shield ? 1.0 : 0.0;
        return Release(index, _impact);
    }

    private double[] Release(int index, double[] result)
    {
        Store(in _live[index], result);
        _live[index] = default;
        _shooters[index] = null;
        _holes = true;
        _free[_freeCount++] = index;
        if (_freeCount == _count) _count = _freeCount = 0;
        return result;
    }

    // Submit the complete tick once. Speculative results never alter live
    // state until the corresponding shot is reached in reverse spawn order.
    public void plan_flights(double delta, bool visualOnly)
    {
        RefreshContacts();
        _frame.Delta = delta;
        _frame.Visual = visualOnly;
        _frame.Ordered = _ordered;
        _frame.Order = _order;
        _frame.Live = _live;
        if (!visualOnly)
            for (int i = 0; i < _ordered; ++i)
                if (_order[i] >= 0) _live[_order[i]].Team = _shooters[_order[i]]?.team ?? 0;
        _traceBatch ??= _frame.Run;
        if (_worker == null) _traceBatch();
        else _worker.Run(_traceBatch);
        _prepared = true;
    }

    private Plan Predicted(int index, int row, double delta, bool visualOnly)
    {
        ref Round shot = ref _live[row];
        bool clear = visualOnly || shot.Ghost;
        if (!clear)
        {
            if (_invalidCount != 0 || _reload) RefreshContacts();
            shot.Team = _shooters[row]?.team ?? 0;
        }
        if (_prepared && index < _frame.Ordered && _frame.Visual == visualOnly && delta == _frame.Delta)
        {
            ref Plan plan = ref _frame.Plans[index];
            if (plan.Generation == shot.Generation && (clear || (plan.Team == shot.Team && plan.Revision == _frame.Revision)))
            {
                plan.Generation = 0;
                ++planned_segments;
                return plan;
            }
            ++retraced_segments;
        }
        _frame.Scratch();
        return _frame.Predict(in shot, delta, clear);
    }

    // Negative means the entire prefix advanced. Otherwise the upper bits
    // identify the first barrier and the low three bits describe the event:
    // 0 authored / terrain, 2 ordered candidates, 3 hull hit, 4 expired, 5 wall.
    public int advance_flights(int index, double delta, bool visualOnly)
    {
        event_victim = null;
        event_obstacle = null;
        for (; index >= 0; --index)
        {
            int row = _order[index];
            if (row < 0) { ++pool_misses; return index << 3; }
            ref Round shot = ref _live[row];
            if (!shot.Active) return index << 3;
            Plan move = Predicted(index, row, delta, visualOnly);
            int status;
            if (move.Blocked && move.Travel > 0 && !visualOnly && !shot.Ghost &&
                (shot.Plain || (move.Count == 0 && !move.Expires)) && _resolver != null &&
                _shooters[row] is { } shooter && (_deviceCount == 0 || !NearDevice(shot.Start, move.End)))
            {
                ++wall_stops;
                status = ContactAt(in move, shooter, shot.Start, shot.Direction, true);
            }
            else if (move.Blocked) status = 0;
            else if (visualOnly || shot.Ghost) status = TravelOnly;
            else
            {
                // Once the exact shield slabs have ruled out a hit there is
                // no reason to export candidate nodes, detach and retest.
                bool exact = shot.Plain && _resolver != null && _deviceCount == 0;
                status = Resolve(in move, shot.Start, shot.Plain, exact);
            }
            if (status == TravelOnly && move.Expires) status = EndOfRange;
            if (status is 0 or 2)
            {
                if (status == 0) ++wall_stops;
                else if (_shieldRequired) ++shield_stops;
                else ++exact_stops;
                return (index << 3) | status;
            }
            event_origin = shot.Start;
            bool contact = status is BodyContact or WallContact;
            shot.Start = contact ? shot.Start + shot.Direction * (float)Math.Min(body_distance, move.Travel) : move.End;
            shot.Age = move.Age;
            shot.Life = move.Life;
            shot.Remaining = move.Remaining;
            shot.Trail = move.Trail;
            shot.Elevation = contact
                ? _frame.Altitude(shot.Start, shot.Elevation, shot.Initial, shot.Descent, shot.Age, delta, shot.Space)
                : move.Elevation;
            // The previous segment and endpoint have the same visual height.
            // Keep the shared trail cap, sampling clock and visit order, even
            // when a smoke/indirect shot interrupts a traced volley.
            if (shot.Tracer >= 0 && shot.Trail > 0.025 && _trails != null &&
                _trails.available() > 0 && _trailView.HasPoint(shot.Start))
            {
                int prior = _trails.size();
                shot.TrailAnchor = _trails.sample_segment(event_origin, shot.Start, shot.Direction,
                    shot.Elevation, shot.TrailOffset, shot.Joined, shot.TrailAnchor, shot.Trail, shot.Tracer);
                shot.Trail = 0;
                if (_trails.size() != prior) ++traced_segments;
            }
            ++batched_segments;
            if (shot.Reused) ++reused_segments;
            shot.Reused = true;
            if (status == TravelOnly) continue;
            if (status == BodyContact)
            {
                event_victim = _actors[_pendingHits[body_row]];
                ++direct_events;
                if (event_shield) ++shield_events;
            }
            else if (status == EndOfRange) ++range_events;
            return (index << 3) | status;
        }
        return -1;
    }

    // Isolated trajectory probes use the same predictor without acquiring a live slot.
    public double[] advance_round(Vector2 start, Vector2 direction, double speed,
        double life, double remaining, double delta, int team, int owner, bool clear)
    {
        RefreshContacts();
        _frame.Scratch();
        var round = new Round { Start = start, Direction = direction, Speed = speed, Life = life,
            Remaining = remaining, Team = team, Space = true };
        Plan move = _frame.Predict(in round, delta, clear || owner >= 0);
        int status = move.Blocked ? 0 : clear ? 1 : owner < 0 ? Resolve(in move, start, false)
            : probe_flight(start, move.End, move.Travel, owner);
        var output = status == 1 ? _singleMove : _singleStop;
        output[0] = status;
        if (status == 1)
        {
            output[1] = move.End.X;
            output[2] = move.End.Y;
            output[3] = move.Life;
            output[4] = move.Remaining;
        }
        return output;
    }
}
