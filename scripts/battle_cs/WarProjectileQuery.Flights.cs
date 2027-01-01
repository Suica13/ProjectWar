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
        internal WarUnitState? Shooter;
        internal bool Active, Plain, Space, Ghost, Reused;
    }

    // Stable slot ids keep presentation references valid even when a row
    // disappears in the middle of the firing order. No round struct moves.
    private Round[] _live = [];
    private int[] _free = [], _order = [];
    private int _count, _freeCount;
    private int _ordered, _appending;
    private bool _holes;
    public long incremental_orders { get; private set; }
    private const int Stride = 7;
    private double[] _published = [];
    private readonly double[] _one = new double[Stride + 2], _impact = new double[Stride + 3];
    private readonly double[] _singleMove = new double[5], _singleStop = new double[1];
    private BattleSurface? _surface;
    private bool _flatDry = true;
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
        _surface = world.Surface ??= new BattleSurface(map, relief, shallow, highAir);
        _flatDry = !_surface.HasRelief && !_surface.HasWater;
        return _flatDry;
    }

    public double projectile_height(Vector2 at)
    {
        if (_flatDry || _surface == null) return 1.0;
        if (_surface.HasRelief) return Math.Min(0, _surface.Ground(at)) + 1.0;
        return _surface.WaterAt(at) ? 1.0 + _surface.Shallow : 1.0;
    }

    internal long FlightGeneration(int index) =>
        (uint)index < (uint)_count ? _live[index].Generation : 0;

    internal bool ReadThreat(int index, long generation, out WarThreatField.Flight result)
    {
        ref readonly var shot = ref _live[index];
        if (!shot.Active || shot.Generation != generation || shot.Shooter == null ||
            !IsInstanceValid(shot.Shooter.Body))
        {
            result = default;
            return false;
        }
        result = new(shot.Start, shot.Direction, shot.Direction * (float)shot.Speed,
            0, shot.Life, shot.Shooter.team);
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
            Array.Resize(ref _free, capacity);
        }
        _live[row] = new Round
        {
            Generation = flight_seeds, Active = true, Start = position, Direction = direction, Speed = speed, Life = life,
            Remaining = remaining, Shooter = shooter, Age = age, Trail = trail, Elevation = elevation,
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
        _holes = true;
        _free[_freeCount++] = index;
        if (_freeCount == _count) _count = _freeCount = 0;
        return result;
    }

    private readonly record struct Segment(Vector2 End, double Travel);

    private int Flight(Vector2 start, Vector2 direction, double speed, double life,
        double remaining, double delta, int team, int owner, bool clear, bool plain, out Segment move)
    {
        move = default;
        if (life <= 0 || speed <= 0 || remaining <= 0) return 0;
        double travel = Math.Min(speed * delta, remaining);
        bool expires = life <= delta || travel >= remaining;
        if (travel <= 0 || (expires && !plain)) return 0;
        Vector2 end = start + direction * (float)travel;
        move = new Segment(end, travel);
        int status = clear ? 1 : owner < 0 ? Probe(start, end, direction, travel, team, plain)
                                          : probe_flight(start, end, travel, owner);
        return status == 1 && expires ? 4 : status;
    }

    // Negative means the entire prefix advanced. Otherwise the upper bits
    // identify the first barrier and the low three bits describe the event:
    // 0 authored / terrain, 2 ordered candidates, 3 hull hit, 4 expired.
    public int advance_flights(int index, double delta, bool visualOnly)
    {
        event_victim = null;
        for (; index >= 0; --index)
        {
            int row = _order[index];
            if (row < 0) { ++pool_misses; return index << 3; }
            ref Round shot = ref _live[row];
            if (!shot.Active) return index << 3;
            int status = Flight(shot.Start, shot.Direction, shot.Speed, shot.Life, shot.Remaining,
                delta, shot.Shooter?.team ?? 0, -1, visualOnly || shot.Ghost, shot.Plain, out var move);
            if (status is 0 or 2)
            {
                if (status == 0) ++wall_stops;
                else if (_shieldRequired) ++shield_stops;
                else ++exact_stops;
                return (index << 3) | status;
            }
            event_origin = shot.Start;
            shot.Start = status == 3 ? shot.Start + shot.Direction * (float)body_distance : move.End;
            shot.Age += delta;
            shot.Life -= delta;
            shot.Remaining -= move.Travel;
            shot.Trail += delta;
            if (!shot.Space && shot.Initial > 1 && shot.Age < shot.Descent)
                shot.Elevation = Mathf.Lerp(shot.Initial, 1.0, shot.Age / shot.Descent);
            else if (!shot.Space && (!_flatDry || shot.Elevation != 1.0))
                shot.Elevation = Mathf.MoveToward(Math.Min(1, shot.Elevation), projectile_height(shot.Start), delta * 160.0);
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
            if (status == 1) continue;
            if (status == 3)
            {
                event_victim = _actors[_pendingHits[body_row]];
                ++direct_events;
                if (event_shield) ++shield_events;
            }
            else ++range_events;
            return (index << 3) | status;
        }
        return -1;
    }

    // A tether, an authored trail or a single manual probe consumes exactly
    // the same geometry but needs the scripted post-step immediately.
    public double[] advance_round(Vector2 start, Vector2 direction, double speed,
        double life, double remaining, double delta, int team, int owner, bool clear)
    {
        int status = Flight(start, direction, speed, life, remaining, delta,
            team, owner, clear, false, out var move);
        var output = status == 1 ? _singleMove : _singleStop;
        output[0] = status;
        if (status == 1)
        {
            output[1] = move.End.X;
            output[2] = move.End.Y;
            output[3] = life - delta;
            output[4] = remaining - move.Travel;
        }
        return output;
    }
}
