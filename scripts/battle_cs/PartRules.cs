using System;

namespace ProjectWar.Battle;

// Location order is part of the debris protocol. A roll for an absent,
// invulnerable or destroyed part is consumed and never rerolled.
internal static class PartRules
{
    internal enum Part : byte { Head, Backpack, LeftArm, RightArm, LeftLeg, RightLeg, Other }

    internal static string Name(Part part) => part switch
    {
        Part.Head => "head", Part.Backpack => "backpack",
        Part.LeftArm => "leftArm", Part.RightArm => "rightArm",
        Part.LeftLeg => "leftLeg", Part.RightLeg => "rightLeg", _ => ""
    };

    internal static Part Parse(string part) => part switch
    {
        "head" => Part.Head, "backpack" => Part.Backpack,
        "leftArm" => Part.LeftArm, "rightArm" => Part.RightArm,
        "leftLeg" => Part.LeftLeg, "rightLeg" => Part.RightLeg, _ => Part.Other
    };

    internal static Part Bone(string bone) => bone switch
    {
        "Head" or "Eye" or "Head_WeaponRoot" => Part.Head,
        "Backpack" or "Backpack_WeaponRoot" => Part.Backpack,
        "LeftArm" or "LeftShoulder" or "ArmL_WeaponRoot" => Part.LeftArm,
        "RightArm" or "RightShoulder" or "ArmR_WeaponRoot" => Part.RightArm,
        "LeftLeg" or "LeftFoot" or "LegL_WeaponRoot" => Part.LeftLeg,
        "RightLeg" or "RightFoot" or "LegR_WeaponRoot" => Part.RightLeg,
        _ => Part.Other
    };

    // Several vehicle rigs put independently destructible parts on one bone.
    internal static Part Layer(string layer, string bone) => layer switch
    {
        "Head" or "Head_Close" or "Eye" or "Mortar_Head" or "Mortar_Head_Close" => Part.Head,
        "ArmL" or "ArmL_1" or "ShoulderL" => Part.LeftArm,
        "ArmR" or "ShoulderR" => Part.RightArm,
        "LeftLeg" or "LeftFoot" => Part.LeftLeg, "RightLeg" or "RightFoot" => Part.RightLeg,
        _ => Bone(bone)
    };

    internal readonly record struct Losses(int Legs, int Arms, bool Backpack)
    {
        internal double Walk => 1.0 - Legs * 0.10;
        internal double Turn => Walk - Arms * 0.05;
        internal double Thrust => Backpack ? 0.75 : 1.0;
        internal double Attack => Math.Pow(0.9, Arms);
        internal double Dp => (Backpack ? 0.8 : 1) * Math.Pow(0.9, Legs) * Math.Pow(0.95, Arms);
    }

    internal readonly record struct Stress(double Force, double Threshold)
    {
        internal static Stress Apply(double damage, double modifier, double hpBefore, double strength)
            => new(damage * modifier, hpBefore * Math.Max(strength, 0) / 300);
        internal bool Exceeds(double roll) => Force * roll > Threshold;
    }

    internal static bool Breakable(bool supported, bool broken, bool dead, bool killingHit,
        bool exploded, bool allowed) => supported && !broken && (!dead || killingHit) && !exploded && allowed;

    internal static bool Ejects(long mask, string part) => (mask & (1L << (int)Parse(part))) != 0;
}
