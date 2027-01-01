using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using Godot;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

public partial class WarBattleGrid
{
    // Results belong to one read-only AI round. Parallel tasks inspect only
    // the managed grid and plain columns. Terrain rays and the final choice
    // of AI action remain ordered on the scene thread.
    private struct TargetPlan
    {
        internal int Round, Target;
        internal double Radius;
    }

    private int _round;
    private TargetPlan[] _targets = [];
    private int[] _searchers = [];
    private Action<int>? _findTarget;
    private static readonly ParallelOptions SearchWorkers = new() { MaxDegreeOfParallelism = 4 };
    public long searches_prepared { get; private set; }
    public long searches_used { get; private set; }
    public long parallel_searches { get; private set; }

    // Focus counts are refreshed by Threats.prepare, less frequently than
    // decision rounds. Do not traverse a Godot Dictionary again for each
    // staggered group. Unversioned callers always supply live values.
    private long _pressureRevision = -1;
    private int[] _lastPressure = [];

    public void prepare_targets(int[] indices, double[] ranges, GDictionary pressure, long revision)
    {
        if (!_thinking || indices.Length == 0 || ranges.Length != indices.Length) return;
        if (_targets.Length != Seats.Length) _targets = new TargetPlan[Seats.Length];
        int count = 0;
        for (int j = 0; j < indices.Length; ++j)
        {
            int i = indices[j];
            if ((uint)i >= _targets.Length || _targets[i].Round == _round) continue;
            _targets[i].Round = _round;
            _targets[i].Radius = ranges[j];
            indices[count++] = i;
        }
        if (count == 0) return;

        // The threat sampler publishes pressure once for the entire round.
        // Flatten it before dispatch. A tie still favours the first candidate
        // in the cell traversal, independent of worker completion order.
        if (revision < 0 || revision != _pressureRevision || _lastPressure.Length != _focus.Length)
        {
            if (_lastPressure.Length != _focus.Length) _lastPressure = new int[_focus.Length];
            else Array.Clear(_lastPressure);
            foreach (var pair in pressure)
            {
                int id = pair.Key.AsInt32();
                if ((uint)id < _lastPressure.Length) _lastPressure[id] = pair.Value.AsInt32();
            }
            _pressureRevision = revision;
        }
        _lastPressure.CopyTo(_focus, 0);
        _searchers = indices;
        searches_prepared += count;
        _searchCount = count;
        try { Worker.Run(_searchBatch ??= SearchBatch); }
        finally { _searchers = []; }
    }

    private int _searchCount;
    private Action? _searchBatch;
    private void SearchBatch()
    {
        if (_searchCount >= 24 && _state.Length >= 384 && System.Environment.ProcessorCount >= 4)
        {
            parallel_searches += _searchCount;
            Parallel.For(0, _searchCount, SearchWorkers, _findTarget ??= Search);
        }
        else for (int j = 0; j < _searchCount; ++j) Search(j);
    }

    private void Search(int j)
    {
        int i = _searchers[j];
        ref TargetPlan plan = ref _targets[i];
        plan.Target = FindTarget(_positions[i], _state[i] >> 3, plan.Radius, null, null, null);
    }

    public Node2D? choose_target(Vector2 origin, int team, double radius, GDictionary pressure,
        Node2D shooter, GodotObject? relief)
    {
        int found = FindTarget(origin, team, radius, pressure, shooter, relief);
        return found < 0 ? null : Units[found];
    }

    // Only the AI planner calls this overload. Editor probes and searches
    // using a different pressure dictionary must not consume a cached result.
    public Node2D? target_for(int slot, Vector2 origin, int team, double radius, GDictionary pressure,
        Node2D shooter, GodotObject? relief)
    {
        if (_thinking && relief == null && (uint)slot < _targets.Length && _targets[slot].Round == _round
            && radius == _targets[slot].Radius && team == Side(slot) && origin == _positions[slot]
            && shooter == Units[slot])
        {
            searches_used++;
            int id = _targets[slot].Target;
            return id < 0 ? null : Units[id];
        }
        return choose_target(origin, team, radius, pressure, shooter, relief);
    }

    // A station can be approached by an entire wave in one AI round.
    // Group the roster once per site, then maintain its ordered members as
    // earlier decisions reserve positions for later ones to take into account.
    private sealed class Station
    {
        internal readonly List<int> Rows = new();
        internal Vector2 Center;
        internal double Radius2;
    }
    private readonly List<Station> _stations = new();
    private int[] _claim = [];
    private Vector2[] _reserved = [], _occupied = [];

    public void seed_stations(int[] tags, Vector2[] positions)
    {
        _claim = tags;
        _reserved = positions;
        if (_occupied.Length < Seats.Length) _occupied = new Vector2[Seats.Length];
        foreach (Station station in _stations) station.Radius2 = -1;
    }

    public void release_station(int id)
    {
        if ((uint)id < _claim.Length) _claim[id] = 0;
    }

    public Vector2 choose_station(WarUnitState actor, int code, Vector2 center, double radius,
        double spacing, Vector2[] candidates)
    {
        while (_stations.Count < code) _stations.Add(new Station { Radius2 = -1 });
        Station station = _stations[code - 1];
        double radius2 = radius * radius;
        var rows = station.Rows;
        if (station.Center != center || station.Radius2 != radius2)
        {
            rows.Clear();
            station.Center = center;
            station.Radius2 = radius2;
            for (int i = 0; i < Seats.Length; ++i)
            {
                int id = Seat(i);
                if (((uint)id < _claim.Length && _claim[id] == code) ||
                    center.DistanceSquaredTo(Location(i)) < radius2) rows.Add(i);
            }
        }

        int occupied = 0;
        foreach (int i in rows)
        {
            var other = Seats[i];
            if (ReferenceEquals(other, actor) || Side(i) != actor.team ||
                other.hp <= 0 || other.awaiting_deployment) continue;
            int id = other.actor_id;
            // A reservation replaces the current position, even for a unit
            // already inside. Recheck withdrawn and redirected reservations.
            if ((uint)id < _claim.Length && _claim[id] == code)
                _occupied[occupied++] = _reserved[id];
            else
            {
                Vector2 position = Location(i);
                if (center.DistanceSquaredTo(position) < radius2) _occupied[occupied++] = position;
            }
        }

        SteeringSample(actor, false, out var origin, out _);
        Vector2 best = center;
        double bestScore = double.PositiveInfinity;
        foreach (var candidate in candidates)
        {
            double score = candidate.DistanceTo(origin);
            if (score >= bestScore) continue;
            for (int j = 0; j < occupied; ++j)
            {
                Vector2 busy = _occupied[j];
                if (candidate.DistanceSquaredTo(busy) >= spacing * spacing) continue;
                score += Math.Max(0, spacing - candidate.DistanceTo(busy)) * 30.0;
                if (score >= bestScore) break;
            }
            if (score < bestScore) { bestScore = score; best = candidate; }
        }
        int slot = actor.actor_id;
        if ((uint)slot < _claim.Length)
        {
            _claim[slot] = code;
            _reserved[slot] = best;
            int row = (uint)slot < Seats.Length && ReferenceEquals(Seats[slot], actor)
                ? slot : Array.IndexOf(Seats, actor);
            if (row >= 0)
            {
                int index = rows.BinarySearch(row);
                if (index < 0) rows.Insert(~index, row);
            }
        }
        return best;
    }

    // Both callers need only a yes/no answer. Do not publish every nearby
    // actor through a Godot Array before checking the first applicable row.
    public bool ally_in_blast(Vector2 center, double radius, int team)
    {
        if (Columns == 0) return false;
        double limit = radius * radius;
        var cursor = new Cursor(this, center, radius);
        for (int i = cursor.Next(); i >= 0; i = cursor.Next())
            if (Eligible(i) && Side(i) == team && center.DistanceSquaredTo(Location(i)) <= limit)
                return true;
        return false;
    }

    public bool recall_threat(Node world, Vector2 center, int team, double radius, double close)
    {
        if (Columns == 0) return false;
        double limit = radius * radius, immediate = close * close;
        var cursor = new Cursor(this, center, radius);
        for (int i = cursor.Next(); i >= 0; i = cursor.Next())
        {
            if (!Eligible(i) || Side(i) == team || Seats[i].parked_by >= 0) continue;
            Vector2 enemy = Location(i);
            double d2 = center.DistanceSquaredTo(enemy);
            if (d2 > limit) continue;
            if (d2 < immediate || world.Call(LineClear, center, enemy).AsBool()) return true;
        }
        return false;
    }

    private int FindTarget(Vector2 origin, int team, double radius, GDictionary? pressure,
        Node2D? shooter, GodotObject? relief)
    {
        var cursor = new Cursor(this, origin, radius);
        double reach2 = radius * radius;
        bool standard = radius <= 1380;
        int target = -1;
        double best = double.PositiveInfinity;
        for (int i = cursor.Next(); i >= 0; i = cursor.Next())
        {
            if (!Eligible(i) || Side(i) == team) continue;
            Vector2 offset = (Location(i) - origin).Abs();
            if (standard && (offset.X > 1200 || offset.Y > 675)) continue;
            double squared = offset.LengthSquared();
            if (squared > reach2) continue;
            // Many searchers visit the same enemy. Fetch its focus once
            // per decision round, after the optional threat refresh.
            ref int focus = ref _focus[i];
            if (pressure != null && (!_thinking || focus < 0))
            {
                if (pressure.TryGetValue(Seat(i), out var p))
                {
                    focus = p.AsInt32();
                    p.Dispose();
                }
                else focus = 0;
            }
            double score = squared * HealthWeight(i) * (1.0 + 0.12 * focus);
            if (score >= best) continue;
            if (relief != null && shooter != null && !relief.Call(Sight, shooter, Units[i]).AsBool()) continue;
            target = i;
            best = score;
        }
        return target;
    }
}
