using Godot;
using System;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

// Numerical rules have no scene or Variant dependencies. Components retain
// definition order and are collected into a stack span for the usual 1-3 types.
internal static class BattleAttack
{
    internal readonly record struct Component(double Value, double Bonus, double Percent, double Flat, bool Beam);
    internal readonly record struct Damage(double Amount, double BeamRatio, double Shield, double Spill);
    internal readonly record struct Response(double Dp, double Stun, bool Down, int Event, double Extra);

    // Apply action protection after flat defenses. Only melee hits qualify for
    // tackle HP protection, while all DP qualifies for both maneuvers.
    internal static double Protection(bool active, int level) => active ? (level >= 3 ? 0.25 : 0.5) : 1.0;
    internal static double ArmorDp(int level) => level >= 2 ? 0.65 : 0.75;
    internal static double ComboDp(int level) => level >= 3 ? 0.5 : ArmorDp(level);

    internal static Damage Evaluate(ReadOnlySpan<Component> parts, double bonus, double multiplier,
        double critical, bool guarding, double protection, double trueDamage, double shield)
    {
        double total = 0, beam = 0;
        foreach (ref readonly var part in parts)
        {
            double value = part.Value * (1 + (bonus + part.Bonus) * multiplier / 100);
            value = Math.Max(0, value * (1 - part.Percent / 100) - part.Flat);
            total += value;
            if (part.Beam) beam += value;
        }
        double amount = double.IsNaN(trueDamage)
            ? Math.Round(total * critical * (guarding ? 0.75 : 1.0), MidpointRounding.AwayFromZero)
            : trueDamage;
        amount *= protection;
        return new Damage(amount, beam > 0 ? beam / total : 0, Math.Max(0, shield - amount), Math.Max(0, amount - shield));
    }

    internal static Response React(double dp, double stun, bool down, double protection,
        double damage, double critical, bool guarding, double skillFactor,
        double percent, double flat, double parts, double actionFactor,
        double maximum, double dazeThreshold, double staggerDuration, double dazeDuration,
        double statusStun)
    {
        damage *= critical * (guarding ? 0.75 : 1.0);
        if (down || protection > 0) damage = 0;
        damage *= skillFactor;
        dp += Math.Max(0, damage * (1 - percent * parts / 100) - flat * parts)
              * actionFactor;
        int eventId = 0;
        if (dp >= maximum && !down && protection <= 0)
        {
            dp = maximum;
            down = true;
            stun = staggerDuration;
            eventId = 1;
        }
        else if (dp >= maximum * dazeThreshold && stun <= 0)
        {
            stun = dazeDuration;
            eventId = 2;
        }
        double extra = statusStun > stun && protection <= 0 && !down ? statusStun : 0;
        return new Response(dp, stun, down, eventId, extra);
    }
}

public partial class WarUnitState
{
    private static readonly StringName Absorb = "absorb";
    private enum Contact { Hull, Shield, Wrecked, Shattered }
    private static class DamageKey
    {
        internal static readonly Variant Shell = "shell", Beam = "beam", Shooting = "shooting",
            Melee = "melee", Flat = "flat", Percent = "percent";
    }

    private static GDictionary? Section(GDictionary? source, string key) =>
        source != null && source.TryGetValue(key, out var v) && v.VariantType == Variant.Type.Dictionary
            ? v.AsGodotDictionary() : null;

    private static double Number(GDictionary? source, Variant key, double fallback = 0) =>
        source != null && source.TryGetValue(key, out var v) ? v.AsDouble() : fallback;

    private static BattleAttack.Component ReadDamage(Variant key, double amount, GDictionary bonuses, GDictionary? defenses)
    {
        string kind = key.AsString();
        Variant group = kind switch
        {
            "meleeBeam" => DamageKey.Beam, "meleeShell" => DamageKey.Shell, _ => key
        };
        double bonus = kind switch
        {
            "beam" or "beamAP" or "meleeBeam" => Number(bonuses, DamageKey.Beam),
            "shell" or "shellAP" or "meleeShell" => Number(bonuses, DamageKey.Shell),
            _ => 0
        };
        if (defenses != null && defenses.TryGetValue(group, out var row))
        {
            using var defense = row.AsGodotDictionary();
            return new(amount, bonus, Number(defense, DamageKey.Percent), Number(defense, DamageKey.Flat), kind == "beam");
        }
        return new(amount, bonus, 0, 0, kind == "beam");
    }

    private static BattleAttack.Damage EvaluateHit(GDictionary? components, GDictionary bonuses, GDictionary? defenses,
        double baseBonus, double parts, double critical, bool guarding, double protection,
        double trueDamage, double shieldHp, GDictionary? fallback = null)
    {
        int count = components?.Count ?? 0;
        Span<BattleAttack.Component> rows = count > 8 ? new BattleAttack.Component[count] : stackalloc BattleAttack.Component[8];
        int i = 0;
        if (components != null)
            foreach (var item in components)
                rows[i++] = ReadDamage(item.Key, item.Value.AsDouble(), bonuses, defenses);
        if (i == 0 && fallback != null)
            rows[i++] = ReadDamage(fallback.TryGetValue("type", out var key) ? key : DamageKey.Shell,
                Number(fallback, "damage"), bonuses, defenses);
        return BattleAttack.Evaluate(rows[..i], baseBonus, parts, critical, guarding, protection, trueDamage, shieldHp);
    }

    // Keep each sample live. Loadout changes and equipment damage may replace
    // an armor profile between impacts, including within a single volley.
    public double[] weapon_contact(GDictionary unit, GDictionary weapon, GDictionary bonuses,
        double bonus, double factor, bool hasAttacker, bool shieldHit, double maxHp, Vector2 towards)
    {
        using var components = Section(weapon, "damageComponents");
        using var defenses = Section(unit, "defenses");
        using var shield = Section(unit, "shield");
        using var shieldDefenses = Section(shield, "defenses");
        bool rear = hasAttacker && !Enabled(weapon, "areaDamage") && Vector2.FromAngle((float)facing).Dot(towards) < 0;
        return ApplyContact(components, bonuses, defenses, shieldDefenses, bonus, factor, Label(weapon, "type") == "melee",
            shieldHit, rear, Number(weapon, "trueDamage", double.NaN), maxHp, recovery_field, weapon, towards, true);
    }

    private double[] ApplyContact(GDictionary? components, GDictionary bonuses,
        GDictionary? hull, GDictionary? shield, double skillBonus, double attackFactor,
        bool melee, bool shieldContact, bool rear, double trueDamage, double maxHp,
        GodotObject? field, GDictionary weapon, Vector2 towards, bool live)
    {
        bool bypass = !double.IsNaN(trueDamage);
        bool blocked = hp > 0 && shieldContact && shield_hp > 0 && !bypass;
        double critical = !blocked && rear ? 1.25 : 1.0;
        double bonus = skillBonus + Number(bonuses, melee ? DamageKey.Melee : DamageKey.Shooting);
        double protection = ManeuverProtection(evasion > 0, tackle_remaining > 0 && melee);
        if (boosting && _armorLevel >= 3) protection *= 0.9;
        var hit = EvaluateHit(components, bonuses, blocked ? shield : hull, bonus, attackFactor,
            critical, guarding, protection, trueDamage,
            blocked ? shield_hp : 0, live ? weapon : null);
        double amount = hit.Amount, spill = 0, before = hp;
        Contact contact;
        if (hp <= 0)
        {
            hp -= amount;
            contact = hp <= -maxHp * 0.25 ? Contact.Shattered : Contact.Wrecked;
        }
        else if (blocked)
        {
            shield_hp = hit.Shield;
            spill = hit.Spill;
            hp -= spill;
            contact = Contact.Shield;
        }
        else
        {
            if (field != null && hit.BeamRatio > 0 && !bypass && !melee)
                amount -= field.Call(Absorb, amount * hit.BeamRatio, weapon, towards).AsDouble();
            hp -= amount;
            contact = Contact.Hull;
        }
        if (!live) return Reply([(int)contact, amount, before, critical, spill]);
        using var delivery = Section(weapon, "delivery");
        double impulse = delivery != null && Label(delivery, "kind") == "shock" ? Number(delivery, "force", 350) : double.NaN;
        return Reply([(int)contact, amount, before, critical, spill, impulse, Number(weapon, "statusBurn")]);
    }

    private double ManeuverProtection(bool evading, bool tackling)
        => BattleAttack.Protection(evading, _rollLevel) * (tackling ? BattleAttack.Protection(true, TackleLevel) : 1);

    private double DpSkillFactor(bool armor, bool combo)
        => (armor ? BattleAttack.ArmorDp(_armorLevel) : 1) * (combo ? BattleAttack.ComboDp(_comboLevel) : 1);

    // Shock is emitted before DP changes. Feedback for a daze or knockdown
    // must see the initial stun before the separately authored extra stun.
    public double[] weapon_response(GDictionary unit, GDictionary weapon, double critical,
        bool assaultArmor, bool comboControl, double factor)
    {
        // The tackle still deals hull damage, but must not retrigger a stagger
        // even when the defender already has DP above its daze threshold.
        if (weapon.ContainsKey("tackleAbsorbed")) return Reply([0, 0]);
        using var profile = Section(weapon, "damageProfile");
        using var direct = Section(profile, "direct");
        using var payload = Section(weapon, "nativePayload");
        using var duel = Section(unit, "duel");
        using var defenses = Section(unit, "defenses");
        using var resistance = Section(defenses, "dp");
        double damage = Number(direct, "dp", Number(payload, "DpDamage"));
        var hit = BattleAttack.React(dp, stun_remaining, knocked_down, protection, damage, critical, guarding,
            DpSkillFactor(boosting && assaultArmor, comboControl), Number(resistance, DamageKey.Percent), Number(resistance, DamageKey.Flat),
            factor, ManeuverProtection(evasion > 0, tackle_remaining > 0), Number(duel, "dpMax", 1000), Number(duel, "dazeThresholdRate", 0.75),
            Number(duel, "staggerDuration", 2), Number(duel, "dazeDuration", 1), Number(weapon, "statusStun"));
        dp = hit.Dp;
        stun_remaining = hit.Stun;
        knocked_down = hit.Down;
        dp_delay = Number(duel, "dpRecoveryDelay", 3);
        if (hit.Event != 0) tackle_remaining = 0;
        return Reply([hit.Event, hit.Extra]);
    }

    // Numeric adapters used by existing editor checks, never by a live volley.
    public double[] impact(double dp, double stun, bool down, double protection,
        double damage, double critical, bool guarding, bool assaultArmor, bool comboControl,
        double percent, double flat, double parts, bool tackling, bool evading,
        double maximum, double dazeThreshold, double staggerDuration, double dazeDuration,
        double statusStun)
    {
        var result = BattleAttack.React(dp, stun, down, protection, damage, critical, guarding,
            DpSkillFactor(assaultArmor, comboControl), percent, flat, parts, ManeuverProtection(evading, tackling), maximum, dazeThreshold, staggerDuration, dazeDuration, statusStun);
        return Reply([result.Dp, result.Stun, result.Down ? 1 : 0, result.Event, result.Extra]);
    }

    public double[] resolve_hit(GDictionary components, GDictionary bonuses, GDictionary defenses,
        double baseBonus, double parts, double critical, bool guarding, bool evading, bool tackleMelee,
        double trueDamage, double shieldHp)
    {
        var result = EvaluateHit(components, bonuses, defenses, baseBonus, parts, critical, guarding,
            ManeuverProtection(evading, tackleMelee), trueDamage, shieldHp);
        return Reply([result.Amount, result.BeamRatio, result.Shield, result.Spill]);
    }

    public double[] resolve_contact(GDictionary components, GDictionary bonuses,
        GDictionary hull, GDictionary shield, double skillBonus, double attackFactor,
        bool melee, bool shieldContact, bool rear, double trueDamage, double maxHp,
        GodotObject? field, GDictionary weapon, Vector2 towards)
        => ApplyContact(components, bonuses, hull, shield, skillBonus, attackFactor, melee, shieldContact,
            rear, trueDamage, maxHp, field, weapon, towards, false);
}
