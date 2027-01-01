using System;
using System.Collections.Generic;
using Godot;
using GArray = Godot.Collections.Array;

namespace ProjectWar.Battle;

// One station can own several barrels. Their local sequence shares a cooldown,
// while other stations on the same ship remain free to begin their own volley.
public partial class WarWeaponControllerBattery : RefCounted
{
    private int[][] _barrels = [];
    private double[] _ready = [];
    public int cursor { get; private set; }
    public double cycle { get; private set; }

    // The editor inspects station membership only when rebuilding its plan.
    public GArray stations
    {
        get
        {
            var result = new GArray();
            foreach (var station in _barrels) result.Add(station);
            return result;
        }
    }

    internal void Setup(GArray mounts, bool fixedMounts, double period)
    {
        var byBone = new Dictionary<string, int>(StringComparer.Ordinal);
        var groups = new List<List<int>>();
        for (int i = 0; i < mounts.Count; ++i)
        {
            using var row = mounts[i];
            using var mount = row.AsGodotDictionary();
            string key = fixedMounts ? i.ToString() : mount["bone"].AsString();
            if (!byBone.TryGetValue(key, out int index))
            {
                byBone.Add(key, index = groups.Count);
                groups.Add([]);
            }
            groups[index].Add(i);
        }
        _barrels = new int[groups.Count][];
        for (int i = 0; i < groups.Count; ++i) _barrels[i] = groups[i].ToArray();
        _ready = new double[groups.Count];
        cycle = period;
    }

    public double interval() => cycle / _barrels.Length;

    public int reserve(double now)
    {
        for (int n = 0; n < _ready.Length; ++n)
        {
            int index = (cursor + n) % _ready.Length;
            if (_ready[index] > now + 0.000001) continue;
            _ready[index] = now + cycle;
            cursor = (index + 1) % _ready.Length;
            return index;
        }
        return -1;
    }

    public int barrel(int station, int round) =>
        _barrels[station][round % _barrels[station].Length];
}
