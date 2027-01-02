using System;
using Godot;
using GArray = Godot.Collections.Array;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// Form changes are synchronous. The scene replaces the model and rebinds
// its catalog before the new slots are selected. Pilot transfers serialize
// this same six-column table by weapon ID, including stowed form weapons.
public partial class WarUnitState
{
    private readonly record struct HullSource(int Main, int Sub, string Equipped, string Secondary, double Health, double Shield);
    private HullSource _source;
    public GDictionary form_stock { get; set; } = new();

    public bool needs_original_hull(GDictionary config) =>
        Label(config, "authored_form") is "armor_purge" or "ejection";

    public bool retain_stock(GDictionary spec) =>
        Label(spec, "type") != "ejection" || Enabled(spec, "preserveAmmo");

    public void preserve_hull(double previousShield, bool eject, Variant weaponIds)
    {
        using var ids = weaponIds.AsGodotArray();
        string name = (uint)slot < ids.Count ? ids[slot].AsString() : "";
        string sub = (uint)secondary_slot < ids.Count ? ids[secondary_slot].AsString() : "";
        _source = new(slot, secondary_slot, name, sub,
            eject ? 1 : hp / Math.Max(1, maximum_hp),
            eject ? 1 : shield_hp / Math.Max(1, previousShield));
    }

    public void inherit_health(double shield)
    {
        hp = _source.Health * maximum_hp;
        shield_hp = _source.Shield * shield;
    }

    public void inherit_slots(GDictionary model, Variant names, GDictionary transfer, bool eject, bool purge)
    {
        using var ids = names.AsGodotArray();
        using var mains = model["main_slots"].AsGodotArray();
        using var subs = model["secondary_slots"].AsGodotArray();
        int selected;
        if (eject)
        {
            using var unit = model["unit"].AsGodotDictionary();
            selected = spawn_slot(Label(unit, "id") == "Pilot", mains, model["weapons"]);
        }
        else selected = ids.IndexOf(_source.Equipped);
        if (selected < 0 || !mains.Contains(selected)) selected = mains.Count > 0 ? mains[0].AsInt32() : 0;
        slot = selected;
        int secondary = eject ? -1 : ids.IndexOf(_source.Secondary);
        secondary_slot = secondary >= 0 && subs.Contains(secondary) ? secondary :
            subs.Count > 0 ? subs[0].AsInt32() : -1;
        if (!purge) return;
        foreach (var pair in transfer)
        {
            int dest = pair.Key.AsInt32(), previous = pair.Value.AsInt32();
            if (previous == _source.Main && mains.Contains(dest)) slot = dest;
            if (previous == _source.Sub && subs.Contains(dest)) secondary_slot = dest;
        }
        form_stock.Clear();
        turret_angles.Clear();
        guarding = false;
    }

    // The cold boundary takes the live exposed arrays once on either side
    // of arsenal.reset(). The fresh reserve column contains per-slot limits.
    public void exchange_stock(bool save, bool purge, GDictionary table, GDictionary transfer,
        Variant names, int[] capacity, Variant loaded, Variant reserve, Variant heatColumn,
        Variant lockColumn, Variant reloadColumn, Variant readyColumn)
    {
        using var ids = names.AsGodotArray();
        using var rounds = loaded.AsGodotArray();
        using var stock = reserve.AsGodotArray();
        using var heats = heatColumn.AsGodotArray();
        using var locked = lockColumn.AsGodotArray();
        using var reloading = reloadColumn.AsGodotArray();
        using var ready = readyColumn.AsGodotArray();
        for (int i = 0, n = ids.Count; i < n; ++i)
        {
            if (save)
            {
                using var key = purge ? (Variant)i : ids[i];
                using var row = new GArray { rounds[i], stock[i], heats[i], locked[i], reloading[i], ready[i] };
                table[key] = row;
                continue;
            }
            if (purge && !transfer.ContainsKey(i)) continue;
            using var lookup = purge ? transfer[i] : ids[i];
            if (!table.TryGetValue(lookup, out var old)) continue;
            using (old)
            using (var row = old.AsGodotArray())
            {
                rounds[i] = Math.Min(capacity[i], row[0].AsInt32());
                stock[i] = Math.Min(stock[i].AsInt32(), row[1].AsInt32());
                heats[i] = row[2];
                locked[i] = row[3];
                reloading[i] = row[4];
                ready[i] = row[5];
            }
        }
    }
}
