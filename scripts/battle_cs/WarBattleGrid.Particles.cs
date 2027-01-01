namespace ProjectWar.Battle;

// Stage only active emitters for the scene. Seats already share the simulation
// rows. No positions, poses or time are cached across render/physics ticks.
public partial class WarBattleGrid
{
    private int[] _emitters = [];
    private static readonly int[] EmptyEmitters = [0];

    // Slot zero holds the number of valid indices. These are indices into
    // world.actors, not actor IDs (e.g. after boarding and pilot transfers).
    private int[] EmitterBuffer(int length)
    {
        if (_emitters.Length < length + 1) _emitters = new int[length + 1];
        return _emitters;
    }

    public int[] blade_emitters(long paintedAt)
    {
        var output = EmitterBuffer(Seats.Length);
        int count = 0;
        for (int i = 0; i < Seats.Length; i++)
        {
            var seat = Seats[i];
            if (seat.presentation_active && seat.hp > 0 && seat.Weapons.combo >= 0 &&
                (paintedAt < 0 || seat.Rig.PaintedAt == paintedAt))
                output[++count] = i;
        }
        output[0] = count;
        return count == 0 ? EmptyEmitters : output;
    }

    public void body_emitters(Godot.Collections.Array bodies, Godot.Collections.Array systems)
    {
        bodies.Clear();
        systems.Clear();
        foreach (var seat in Seats)
        {
            if (!seat.HasBodyEffects) continue;
            bodies.Add(seat.Body);
            if (seat.HasGroundEffect) systems.Add(seat.Body);
        }
    }

    public int[] exhaust_emitters(bool jets)
    {
        var output = EmitterBuffer(Seats.Length);
        int count = 0;
        for (int i = 0; i < Seats.Length; i++)
        {
            var seat = Seats[i];
            if (!seat.presentation_active || seat.hp <= 0 || seat.silhouette || !seat.EmitsExhaust(jets))
                continue;
            output[++count] = i;
        }
        output[0] = count;
        return count == 0 ? EmptyEmitters : output;
    }

    // Standalone previews may pass a subset without rebinding the battle's
    // storage. The same predicate applies to every full roster and subset.
    public int[] contact_emitters(bool wetWeather) => ContactEmitters(wetWeather, null);

    public int[] contact_subset(bool wetWeather, Godot.Collections.Array subset)
        => ContactEmitters(wetWeather, subset);

    private int[] ContactEmitters(bool wetWeather, Godot.Collections.Array? subset)
    {
        int length = subset?.Count ?? Seats.Length;
        var output = EmitterBuffer(length);
        int count = 0;
        for (int i = 0; i < length; i++)
        {
            var seat = subset == null ? Seats[i] :
                subset[i].AsGodotObject().Get(State).As<WarUnitState>();
            if (!seat.over_water && !wetWeather) continue;
            if (!seat.presentation_active || seat.hp <= 0 || seat.in_space || seat.awaiting_deployment ||
                seat.entry_remaining > 0 || seat.cliff_fall || seat.flying ||
                seat.elevation > (seat.over_water ? 8 : 2)) continue;
            output[++count] = i;
        }
        output[0] = count;
        return count == 0 ? EmptyEmitters : output;
    }
}

public partial class WarMotorKernel
{
    internal bool PermanentJet => _aircraft;
    internal bool NoJet => IsTank && !_allowed;
}

public partial class WarUnitState
{
    private static readonly Godot.Variant BackpackTag = "backpack";
    public double smoke_threshold { get; set; } = 0.3;
    public bool emergency_return_ready { get; set; }
    internal bool HasGroundEffect => hp > 0 && !silhouette && active_system && _overdrive;
    internal bool HasBodyEffects
    {
        get
        {
            if (!presentation_active) return false;
            if (emergency_return_remaining >= 0 && !emergency_return_ready) return true;
            if (hp <= 0) return !exploded;
            return invulnerable > 0 || burn_remaining > 0 || boost_exhausted || stun_remaining > 0 ||
                tackle_remaining > 0 || active_system || hp < maximum_hp * smoke_threshold ||
                Weapons.charge_slot >= 0 || Weapons.secondary_charge_slot >= 0 ||
                clash.Count != 0 || part_damage.ContainsKey(BackpackTag) || Weapons.HasJobs;
        }
    }

    internal bool EmitsExhaust(bool jets)
    {
        // SFS hides the rider's own visual motion. The aircraft still emits
        // through its dedicated lower plane. Trail samples intentionally use
        // actual velocity in space, jets use the current displayed pose.
        if (jets && _motor.NoJet) return false;
        if (_motor.PermanentJet || evasion > 0 || tackle_remaining > 0) return true;
        bool cruise = in_space || _motor.boost_pose;
        if (!jets)
        {
            if (boosting || (flying && !in_space)) return true;
            return cruise && (in_space ? Body.Velocity.LengthSquared() > 1 :
                Rig.moving && mount_info.Count == 0);
        }
        if (!cruise && boost_exhausted && !_overboost) return false;
        if (flying && !in_space) return true;
        return ((cruise && Rig.moving) || (!in_space && Rig.boosting)) && mount_info.Count == 0;
    }
}
