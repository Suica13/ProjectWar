using Godot;
using System;
using V = System.Numerics.Vector2;

namespace Thousand;

// Upload one tightly packed buffer per visual layer, never one engine call per sprite.
internal sealed class SpriteStream
{
    private readonly MultiMesh mesh;
    private readonly MultiMeshInstance2D node;
    private float[] column;
    private int at;

    internal SpriteStream(Node2D parent, int capacity, int z, Texture2D? texture, Shader? shader)
    {
        column = new float[capacity * 12];
        mesh = new MultiMesh
        {
            TransformFormat = MultiMesh.TransformFormatEnum.Transform2D,
            UseCustomData = true,
            Mesh = new QuadMesh { Size = Vector2.One },
            InstanceCount = capacity, VisibleInstanceCount = 0
        };
        node = new MultiMeshInstance2D
        {
            Multimesh = mesh, Texture = texture,
            TextureFilter = CanvasItem.TextureFilterEnum.Nearest,
            PhysicsInterpolationMode = Node.PhysicsInterpolationModeEnum.Off,
            ZIndex = z
        };
        if (shader != null) node.Material = new ShaderMaterial { Shader = shader };
        parent.AddChild(node);
    }

    internal void Add(V pos, float cos, float sin, float width, float height,
        float x, float y, float z = 0, float w = 0)
    {
        if (at == column.Length)
        {
            Array.Resize(ref column, column.Length * 2);
            mesh.InstanceCount = column.Length / 12;
        }
        var row = column.AsSpan(at,12);
        row[0] = cos * width; row[1] = -sin * height; row[3] = pos.X;
        row[4] = sin * width; row[5] = cos * height; row[7] = pos.Y;
        row[8] = x; row[9] = y; row[10] = z; row[11] = w;
        at += 12;
    }

    internal void Commit()
    {
        if (at > 0) mesh.Buffer = column;
        mesh.VisibleInstanceCount = at / 12;
        at = 0;
    }
}
