using Godot;
using System;

namespace ProjectWar.Debug;

// Headless smoke runs quit immediately after destroying an entire battlefield.
// Finish releasing managed wrappers while the engine can still service them.
public partial class NetworkSmokeCleanup : RefCounted
{
    public void drain()
    {
        GC.Collect();
        GC.WaitForPendingFinalizers();
    }
}
