using Godot;
using GArray = Godot.Collections.Array;

namespace ProjectWar.Battle;

// A seat can run stand-alone in the editor or join the battle roster.
// Timers and held inputs always read from this row, never from a scene cache.
internal struct WeaponRow
{
    public double battery_clock, supply_elapsed, switch_remaining, channel_remaining, artillery_age, charge, secondary_charge, combo_age;
    public int artillery_slot, aiming_artillery, charge_slot, secondary_charge_slot, combo, combo_slot;
    public bool primary_held, secondary_held, wrist_active, combo_buffered, counter_stance;

    internal static WeaponRow Initial => new()
    {
        artillery_slot = -1, aiming_artillery = -1, charge_slot = -1,
        secondary_charge_slot = -1, combo = -1, combo_slot = -1
    };
}

public partial class WarWeaponController
{
    private WeaponRow[] _rows = [WeaponRow.Initial];
    private int _row;
    private ref WeaponRow Data => ref _rows[_row];

    internal void Attach(WeaponRow[] roster, int index)
    {
        roster[index] = Data;
        _rows = roster;
        _row = index;
    }

    internal void Detach()
    {
        UseBank(null);
        _rows = [Data];
        _row = 0;
    }

    // Read-only from GDScript. Only changed values are published, including
    // immediate writes from event listeners or replication. This avoids a
    // managed property call on every pose, AI and HUD read.
    public GArray presentation { get; } = [
        0d, 0d, 0d, 0d, -1, -1, -1, -1, -1, -1, false, false, false, false, false, false,
        new Godot.Collections.Dictionary(), new Godot.Collections.Dictionary()
    ];

    private void Write(ref double field, double value, int index)
    {
        if (field == value) return;
        field = value;
        presentation[index] = value;
    }
    private void Write(ref int field, int value, int index)
    {
        if (field == value) return;
        field = value;
        presentation[index] = value;
    }
    private void Write(ref bool field, bool value, int index)
    {
        if (field == value) return;
        field = value;
        presentation[index] = value;
    }

    public double battery_clock { get => Data.battery_clock; set => Data.battery_clock = value; }
    public double supply_elapsed { get => Data.supply_elapsed; set => Data.supply_elapsed = value; }
    public double switch_remaining { get => Data.switch_remaining; set => Write(ref Data.switch_remaining, value, 0); }
    public double channel_remaining { get => Data.channel_remaining; set => Write(ref Data.channel_remaining, value, 1); }
    public double artillery_age { get => Data.artillery_age; set => Data.artillery_age = value; }
    public double charge { get => Data.charge; set => Write(ref Data.charge, value, 2); }
    public double secondary_charge { get => Data.secondary_charge; set => Write(ref Data.secondary_charge, value, 3); }
    public double combo_age { get => Data.combo_age; set => Data.combo_age = value; }
    public int artillery_slot { get => Data.artillery_slot; set => Write(ref Data.artillery_slot, value, 4); }
    public int aiming_artillery { get => Data.aiming_artillery; set => Write(ref Data.aiming_artillery, value, 5); }
    public int charge_slot { get => Data.charge_slot; set => Write(ref Data.charge_slot, value, 6); }
    public int secondary_charge_slot { get => Data.secondary_charge_slot; set => Write(ref Data.secondary_charge_slot, value, 7); }
    public int combo { get => Data.combo; set => Write(ref Data.combo, value, 8); }
    public int combo_slot { get => Data.combo_slot; set => Write(ref Data.combo_slot, value, 9); }
    public bool primary_held { get => Data.primary_held; set => Write(ref Data.primary_held, value, 10); }
    public bool secondary_held { get => Data.secondary_held; set => Write(ref Data.secondary_held, value, 11); }
    public bool wrist_active { get => Data.wrist_active; set => Write(ref Data.wrist_active, value, 12); }
    public bool combo_buffered { get => Data.combo_buffered; set => Write(ref Data.combo_buffered, value, 13); }
    public bool counter_stance { get => Data.counter_stance; set => Write(ref Data.counter_stance, value, 14); }
}
