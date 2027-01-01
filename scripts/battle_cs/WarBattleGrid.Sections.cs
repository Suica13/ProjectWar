using Godot;
using System.Diagnostics;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// The test arena opts in only for the measured window. Record elapsed wall
// time around complete phases, including worker waits. Never read a stopwatch
// per actor. Separate grids (preview, client, world) do not share counters.
public partial class WarBattleGrid
{
    internal SectionTotals? Sections { get; private set; }
    // Take two snapshots per benchmark window. These counters cover managed
    // allocations on all threads, not the Godot allocator or video memory.
    public long[] managed_counters() =>
    [
        System.GC.GetTotalAllocatedBytes(false),
        System.GC.GetTotalPauseDuration().Ticks,
        System.GC.CollectionCount(0), System.GC.CollectionCount(1), System.GC.CollectionCount(2)
    ];

    public void begin_sections() => Sections = new SectionTotals();

    public GDictionary section_allocations()
    {
        var bytes = new GDictionary();
        if (Sections != null)
            foreach (var pair in Sections.Bytes)
                bytes[pair.Key] = pair.Value;
        return bytes;
    }

    public GDictionary end_sections()
    {
        var values = new GDictionary();
        if (Sections != null)
            foreach (var entry in Sections.Elapsed)
                values[entry.Key] = entry.Value * (1000.0 / Stopwatch.Frequency);
        Sections = null;
        return values;
    }

    internal sealed class SectionTotals
    {
        internal readonly System.Collections.Generic.Dictionary<string, long> Elapsed = new();
        // Current main thread only. As with timings, nested scopes overlap.
        internal readonly System.Collections.Generic.Dictionary<string, long> Bytes = new();
        internal Interval Measure(string name) => new(this, name);

        internal readonly struct Interval : System.IDisposable
        {
            private readonly SectionTotals _target;
            private readonly string _name;
            private readonly long _start, _bytes;
            internal Interval(SectionTotals target, string name)
            {
                _target = target;
                _name = name;
                _bytes = System.GC.GetAllocatedBytesForCurrentThread();
                _start = Stopwatch.GetTimestamp();
            }

            public void Dispose()
            {
                long elapsed = Stopwatch.GetTimestamp() - _start;
                long bytes = System.GC.GetAllocatedBytesForCurrentThread() - _bytes;
                _target.Bytes.TryGetValue(_name, out long previous);
                _target.Bytes[_name] = previous + bytes;
                _target.Elapsed.TryGetValue(_name, out long total);
                _target.Elapsed[_name] = total + elapsed;
            }
        }
    }
}
