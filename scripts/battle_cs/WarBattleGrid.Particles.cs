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
            if (seat.presentation_active && seat.hp > 0 && seat.Weapons.combo >= 0 && seat.Weapons.DashSpeed == 0 &&
                (paintedAt < 0 || seat.Rig.PaintedAt == paintedAt))
                output[++count] = i;
        }
        output[0] = count;
        return count == 0 ? EmptyEmitters : output;
    }

    // Masks accompany the ordered body references. Keep the references, not
    // actor ids, since a pilot can swap places in the roster before drawing.
    public int[] body_emitters(Godot.Collections.Array bodies, Godot.Collections.Array systems)
    {
        bodies.Clear();
        systems.Clear();
        var masks = EmitterBuffer(Seats.Length);
        int count = 0;
        foreach (var seat in Seats)
        {
            if (!seat.presentation_active) continue;
            if (seat.HasGroundEffect) systems.Add(seat.Body);
            int flags = seat.BodyChannels();
            if (flags == 0) continue;
            bodies.Add(seat.Body);
            masks[count++] = flags;
        }
        return count == 0 ? EmptyEmitters : masks;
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
    // Kept in the same bit order as combat_effects.gd. The draw pass consumes
    // only the properties needed to pose each channel, not the full actor.
    internal int BodyChannels()
    {
        const int Recall = 1, Dying = 2, Tackle = 4, Clash = 8, Protection = 16,
            Fire = 32, Overboost = 64, Backpack = 128, Stun = 256, Exhausted = 512,
            LowHp = 1024, Gathering = 2048, Charging = 4096;
        int channels = emergency_return_remaining >= 0 && !emergency_return_ready ? Recall : 0;
        if (hp <= 0) return exploded ? channels : channels | Dying;
        if (invulnerable > 0) channels |= Protection;
        if (active_system && _overboost) channels |= Overboost;
        if (boost_exhausted) channels |= Exhausted;
        if (hp < maximum_hp * smoke_threshold) channels |= LowHp;
        if (!silhouette)
        {
            if (tackle_remaining > 0) channels |= Tackle;
            if (clash.Count != 0) channels |= Clash;
            if (burn_remaining > 0) channels |= Fire;
            if (part_damage.Count != 0 && part_damage.ContainsKey(BackpackTag)) channels |= Backpack;
            if (Weapons.charge_slot >= 0 || Weapons.secondary_charge_slot >= 0) channels |= Charging;
            if (!guarding && Weapons.MayGather) channels |= Gathering;
        }
        if (stun_remaining > 0 && Rig.state_clip == "Common_Stun") channels |= Stun;
        return channels;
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

public partial class WarWeaponController
{
    private static readonly Godot.Variant GatheringTuning = "tuning", GatheringWindup = "windup";

    // A live private burst already knows its timing. An ordinary round
    // queued for spacing alone has no wind-up and needs no public preview
    // dictionary. Editable, replicated and charging jobs retain the normal
    // resolver including its live weapon and attachment checks.
    internal bool MayGather
    {
        get
        {
            if (_publicJobs != null) return _publicJobs.Count != 0;
            if (_roundCount == 0) return false;
            ref var round = ref _rounds[0];
            if (round.Age > 0) return true;
            if (round.Time <= 0 || round.Slot == charge_slot || round.Slot == secondary_charge_slot)
                return false;
            var shot = round.View ??= round.Shot.AsGodotDictionary();
            if (!shot.TryGetValue(GatheringTuning, out var entry)) return false;
            using (entry)
            {
                if (entry.VariantType != Godot.Variant.Type.Dictionary) return true;
                using var tuning = entry.AsGodotDictionary();
                return tuning.TryGetValue(GatheringWindup, out var windup) && windup.AsDouble() > 0;
            }
        }
    }
}
