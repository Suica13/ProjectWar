using Godot;
using System;
using System.Collections.Generic;

namespace ProjectWar.Battle;

// Pose math can be shared by actors with the same authored bindings even if
// their texture sheets, frame rectangles and paint jobs differ. Only store
// numbers here. Sprite references remain local to their owner.
public partial class WarLayerBatch
{
    internal readonly record struct Bone(int Index, double X, double Y, double Height,
        double Angle, double Rotation, Vector2 Offset, Vector2 Scale)
    {
        internal Joint Solve(double[] values, bool matrix = true)
        {
            int i = Index;
            double angle = (Angle + values[i + 2]) * (Math.PI / 180);
            var pos = new Vector2((float)(Y + values[i + 1]),
                (float)(X + values[i] - Height - values[i + 3]));
            if (Offset != Vector2.Zero) pos += Offset.Rotated((float)angle);
            float rotation = (float)(angle + Math.PI / 2 + Rotation);
            var local = matrix ? new Transform2D(rotation, Scale, 0, pos) : Transform2D.Identity;
            local.Origin = pos;
            return new(local, rotation);
        }
    }

    internal readonly record struct Joint(Transform2D Local, float Rotation);

    // A bounded FIFO per layout. No arrays escape the submission loop. On
    // eviction reuse the old slot, not a new array for every mixed pose.
    internal sealed class Layout
    {
        private const int Capacity = 96;
        private readonly Bone[] _bones;
        private readonly Dictionary<long, Joint[]> _frames = new();
        private readonly long[] _keys = new long[Capacity];
        private int _cursor;

        internal Layout(List<Layer> layers)
        {
            _bones = new Bone[layers.Count];
            for (int i = 0; i < _bones.Length; i++) _bones[i] = layers[i].Bone;
        }

        internal bool Matches(List<Layer> layers)
        {
            if (_bones.Length != layers.Count) return false;
            for (int i = 0; i < _bones.Length; i++)
                if (_bones[i] != layers[i].Bone) return false;
            return true;
        }

        internal Joint[] Solve(long key, double[] values, WarUnitBatch owner)
        {
            if (_frames.TryGetValue(key, out var frame))
            {
                ++owner.pose_hits;
                return frame;
            }
            ++owner.pose_misses;
            if (_frames.Count == Capacity)
            {
                long old = _keys[_cursor];
                frame = _frames[old];
                _frames.Remove(old);
            }
            else frame = new Joint[_bones.Length];
            for (int j = 0; j < frame.Length; j++)
            {
                ref readonly var bone = ref _bones[j];
                if (bone.Index >= 0 && bone.Index + 3 < values.Length)
                    frame[j] = bone.Solve(values);
            }
            _keys[_cursor] = key;
            _cursor = (_cursor + 1) % Capacity;
            _frames.Add(key, frame);
            return frame;
        }
    }
}

public partial class WarUnitBatch
{
    // The index belongs to the battlefield and expires with it. A hash hit
    // must still match every numeric attachment, including scale and offsets.
    private readonly Dictionary<int, WarLayerBatch.Layout> _layouts = new();
    public long pose_hits { get; internal set; }
    public long pose_misses { get; internal set; }
    public long deferred_updates { get; internal set; }

    internal WarLayerBatch.Layout LayoutFor(List<WarLayerBatch.Layer> layers)
    {
        int key = layers.Count;
        foreach (var layer in layers)
            key = unchecked(key * 31 + layer.Bone.GetHashCode());
        if (_layouts.TryGetValue(key, out var layout) && layout.Matches(layers)) return layout;
        if (_layouts.Count >= 256) _layouts.Clear();
        return _layouts[key] = new WarLayerBatch.Layout(layers);
    }
}
