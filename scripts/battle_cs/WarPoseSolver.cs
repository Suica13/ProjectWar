using Godot;
using System;

namespace ProjectWar.Battle;

/// <summary>Solves uncached blends and turret poses. Bone zero is the virtual root.</summary>
public partial class WarPoseSolver : RefCounted
{
    private readonly record struct Pose(double X, double Y, double Angle, double Height);
    private readonly record struct Bone(int Parent, Pose Local, Pose Rest);
    private Bone[] _bones = [];
    private Pose[] _world = [];

    // Cache the engine's float basis per angle. The CLR math library may differ
    // by one ULP, which would make existing motion packs fail exact validation.
    private Callable _axis;
    private static readonly System.Collections.Generic.Dictionary<float, Vector2> Axes = new();

    private Vector2 Rotate(Vector2 v, float radians)
    {
        if (radians == 0) return v;
        if (!Axes.TryGetValue(radians, out var axis))
        {
            if (Axes.Count >= 8192) Axes.Clear();
            axis = _axis.Call(radians).AsVector2();
            Axes.Add(radians, axis);
        }
        return new Vector2(v.X * axis.X - v.Y * axis.Y, v.X * axis.Y + v.Y * axis.X);
    }

    // Public snake_case methods are the entry points used by GDScript.
    public bool configure(int[] parents, double[] transforms, Callable rotationAxis)
    {
        if (transforms.Length != parents.Length * 6) return false;
        _axis = rotationAxis;
        _bones = new Bone[parents.Length + 1];
        _world = new Pose[_bones.Length];
        for (int i = 0; i < parents.Length; i++)
        {
            if (parents[i] < 0 || parents[i] > i) return false;
            int j = i * 6;
            var local = new Pose(transforms[j], transforms[j + 1], transforms[j + 2], 0);
            var rest = new Pose(transforms[j + 3], transforms[j + 4], transforms[j + 5], 0);
            _bones[i + 1] = new Bone(parents[i], local, rest);
        }
        return true;
    }

    public double[] evaluate(double[] channels, bool legacy)
    {
        if (channels.Length != _bones.Length * 4) return [];
        // PackedFloat64Array -> double[] is already a private managed copy.
        // Reuse it as output. Earlier channels are no longer needed.
        var result = channels;
        Array.Clear(result, 0, 4);
        for (int i = 1; i < _bones.Length; i++)
        {
            ref readonly var b = ref _bones[i];
            ref readonly var parent = ref _world[b.Parent];
            int j = i * 4;
            bool keyed = !double.IsNaN(channels[j]);
            Pose delta = keyed ? new(channels[j], channels[j + 1], channels[j + 2], channels[j + 3]) : default;
            ref var value = ref _world[i];
            if (keyed && legacy)
            {
                value = new Pose(b.Rest.X + delta.X, b.Rest.Y + delta.Y,
                    b.Rest.Angle + delta.Angle, delta.Height);
            }
            else
            {
                // The editor's local X axis points down. Match its float Vector2
                // rotation and keep double precision for parent accumulation.
                var offset = new Vector2((float)(b.Local.Y + delta.Y), (float)(b.Local.X + delta.X));
                if (offset != Vector2.Zero)
                    offset = Rotate(offset, (float)(parent.Angle * (Math.PI / 180)));
                value = new Pose(parent.X + offset.Y, parent.Y + offset.X,
                    parent.Angle + (b.Local.Angle + delta.Angle), parent.Height + delta.Height);
            }
            result[j] = value.X - b.Rest.X;
            result[j + 1] = value.Y - b.Rest.Y;
            result[j + 2] = value.Angle - b.Rest.Angle;
            result[j + 3] = value.Height;
        }
        return result;
    }
}
