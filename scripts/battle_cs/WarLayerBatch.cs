using Godot;
using System;
using System.Collections.Generic;
using GArray = Godot.Collections.Array;

namespace ProjectWar.Battle;

/// <summary>One instance per visual build. Timed cells still advance in gm_visual.gd.</summary>
public partial class WarLayerBatch : RefCounted
{
    private readonly record struct Layer(Sprite2D Sprite, int Index, double X, double Y,
        double Height, double Angle, double Rotation, Vector2 Offset);

    private readonly List<Layer> _bindings = new();
    private readonly List<Layer> _layers = new();
    private sealed class Caster(Sprite2D sprite)
    {
        public readonly Sprite2D Sprite = sprite;
        public Texture2D? Sheet;
        public Rect2 Rect, Source;
        public int Frame = -1;
    }

    private readonly List<Caster> _casters = new();
    private double[]? _previous;

    // PoseFrame.values is immutable. Only copy a packed array across the
    // language boundary on the first use of that frame, across all units.
    // Cache IDs and numbers only, never the actors or their painted textures.
    private const int FrameLimit = 2048;
    private static readonly Dictionary<long, double[]> Frames = new(FrameLimit);
    private static readonly long[] Keys = new long[FrameLimit];
    private static int _cursor;

    public int register_layer(Sprite2D sprite, int index, double x, double y, double height,
        double angle, double rotation, Vector2 offset)
    {
        _bindings.Add(new Layer(sprite, index, x, y, height, angle, rotation, offset));
        return _bindings.Count - 1;
    }

    public void configure(int[] active)
    {
        _layers.Clear();
        _previous = null;
        foreach (int index in active)
            if ((uint)index < _bindings.Count) _layers.Add(_bindings[index]);
    }

    public void submit(long key, Variant packed, bool force)
    {
        if (!Frames.TryGetValue(key, out var values))
        {
            values = packed.AsFloat64Array();
            Frames.Remove(Keys[_cursor]);
            Frames.Add(key, values);
            Keys[_cursor] = key;
            _cursor = (_cursor + 1) % FrameLimit;
        }
        var last = !force && _previous?.Length == values.Length ? _previous : null;
        foreach (var layer in _layers)
        {
            int i = layer.Index;
            if (i < 0 || i + 3 >= values.Length) continue;
            bool rotated = last == null || last[i + 2] != values[i + 2];
            if (!rotated && last![i] == values[i] && last[i + 1] == values[i + 1] &&
                last[i + 3] == values[i + 3]) continue;
            var sprite = layer.Sprite;
            if (!IsInstanceValid(sprite)) continue;
            double angle = (layer.Angle + values[i + 2]) * (Math.PI / 180);
            var center = new Vector2((float)(layer.Y + values[i + 1]),
                (float)(layer.X + values[i] - layer.Height - values[i + 3]));
            sprite.Position = layer.Offset == Vector2.Zero ? center : center + layer.Offset.Rotated((float)angle);
            if (rotated) sprite.Rotation = (float)(angle + Math.PI / 2 + layer.Rotation);
        }
        _previous = values;
    }

    public void configure_shadows(GArray casters)
    {
        _casters.Clear();
        int count = casters.Count;
        for (int i = 0; i < count; i++)
        {
            using var entry = casters[i];
            using var caster = entry.AsGodotDictionary();
            if (caster["sprite"].AsGodotObject() is Sprite2D sprite) _casters.Add(new Caster(sprite));
        }
    }

    public int paint_shadows(Node2D canvas, Transform2D projection)
    {
        int count = 0;
        foreach (var caster in _casters)
        {
            var sprite = caster.Sprite;
            if (!IsInstanceValid(sprite) || !sprite.Visible || sprite.Texture is not { } texture) continue;
            int frame = sprite.Frame;
            if (texture != caster.Sheet || frame != caster.Frame)
            {
                caster.Frame = frame;
                caster.Sheet = texture;
                var cell = texture.GetSize() / new Vector2(sprite.Hframes, sprite.Vframes);
                caster.Rect = new Rect2(cell * -0.5f, cell);
                caster.Source = new Rect2((Vector2)sprite.FrameCoords * cell, cell);
            }
            canvas.DrawSetTransformMatrix(projection * sprite.Transform);
            canvas.DrawTextureRectRegion(texture, caster.Rect, caster.Source, Colors.Black);
            count++;
        }
        return count;
    }
}
