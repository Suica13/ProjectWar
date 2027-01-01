using Godot;
using System;

namespace ProjectWar.Battle;

// Process exit only. Let wrappers that lost their scene references release
// their native handles before the engine unloads the interop library.
// Never collect on simulation ticks, room changes or battlefield resets.
public partial class WarBattleLifetime : RefCounted
{
    public void drain()
    {
        GC.Collect();
        GC.WaitForPendingFinalizers();
    }
}
