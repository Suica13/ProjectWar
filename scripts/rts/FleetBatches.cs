using Godot;
using System;
using System.Threading.Tasks;
using V = System.Numerics.Vector2;

namespace ProjectWar.Fleet;

// Only the scene thread touches this adapter. Bake each assembled loadout once,
// including its weapon layers, then submit one transform buffer per hull type.
internal sealed class FleetBatches
{
    private sealed class Batch
    {
        private readonly MultiMesh _mesh;
        private int _used;
        private float[] _buffer;
        internal Batch(Node2D parent, Texture2D texture, int count, int z)
        {
            _buffer = new float[12*count];
            _mesh = new MultiMesh {
                TransformFormat = MultiMesh.TransformFormatEnum.Transform2D,
                UseColors = true, Mesh = new QuadMesh { Size = Vector2.One },
                InstanceCount = count, VisibleInstanceCount = 0
            };
            parent.AddChild(new MultiMeshInstance2D {
                Multimesh = _mesh, Texture = texture, ZIndex = z,
                TextureFilter = CanvasItem.TextureFilterEnum.Nearest,
                PhysicsInterpolationMode = Node.PhysicsInterpolationModeEnum.Off
            });
        }
        internal void Add(V p, V axis, float length, float width, Color c)
        {
            if (_used == _buffer.Length)
            {
                Array.Resize(ref _buffer, _buffer.Length*2);
                _mesh.InstanceCount = _buffer.Length/12;
            }
            int k = _used;
            _buffer[k] = axis.X*length; _buffer[k+1] = -axis.Y*width; _buffer[k+3] = p.X;
            _buffer[k+4] = axis.Y*length; _buffer[k+5] = axis.X*width; _buffer[k+7] = p.Y;
            _buffer[k+8] = c.R; _buffer[k+9] = c.G; _buffer[k+10] = c.B; _buffer[k+11] = c.A;
            _used+=12;
        }
        internal void Flush()
        {
            if (_used != 0) _mesh.Buffer = _buffer;
            _mesh.VisibleInstanceCount = _used/12;
            _used = 0;
        }
    }

    private readonly Batch[] _hulls = new Batch[6];
    private readonly int[] _size = new int[6];
    private readonly Batch _traces, _health, _wakes;
    public int Visible { get; private set; }
    private static readonly Color Blue = new("62dbff"), Red = new("ff796e"),
        Tracer = new("ffe3a4"), Missile = new("ffad6a"), Beam = new("ff91c1");

    public FleetBatches(Node2D stage)
    {
        var image = Image.CreateEmpty(1,1,false,Image.Format.Rgba8);
        image.Fill(Colors.White);
        var white = ImageTexture.CreateFromImage(image);
        _wakes = new Batch(stage, white, 512, 0);
        _traces = new Batch(stage, white, 2048, 3);
        _health = new Batch(stage, white, 1024, 4);
    }

    public async Task Bake(Node2D stage, Design[] roster)
    {
        const int cell = 512;
        var atlas = new SubViewport {
            Size = new Vector2I(cell*3,cell*2), TransparentBg = true, World2D = new World2D(),
            RenderTargetUpdateMode = SubViewport.UpdateMode.Always,
            PhysicsInterpolationMode = Node.PhysicsInterpolationModeEnum.Off
        };
        stage.AddChild(atlas);
        try
        {
            var script = GD.Load<GDScript>("res://scripts/gm_visual.gd");
            var catalog = stage.GetNode("/root/Catalog");
            for (int i=0;i<roster.Length;i++)
            {
                var spec = roster[i];
                var model = script.New().As<Node2D>();
                using var config = new Godot.Collections.Dictionary {
                    ["unit"] = spec.Id, ["kit"] = spec.Kit, ["shield"] = true, ["module"] = 0, ["primary"] = 0
                };
                model.Set("model", catalog.Call("model",config));
                model.Set("weapon_slot",spec.Slot);
                model.Position = new Vector2(i%3+.5f,i/3+.5f) * cell;
                atlas.AddChild(model);
                model.Call("update_pose",0.0);
                // gm_visual normally applies the action camera's 4.16x ship expansion.
                // The tactical view works in authored mount coordinates.
                model.Scale = Vector2.One * (i < 2 ? 1f : i < 4 ? 1.55f : .8f);
                model.SetProcess(false);
            }
            for (int i=0;i<3;i++)
                await stage.ToSignal(RenderingServer.Singleton,RenderingServer.SignalName.FramePostDraw);
            using var source = atlas.GetTexture().GetImage();
            for (int i=0;i<roster.Length;i++)
            {
                Vector2I corner = new(i%3 * cell, i/3 * cell);
                using var tile = source.GetRegion(new Rect2I(corner,new Vector2I(cell,cell)));
                Rect2I rect = tile.GetUsedRect();
                if (!rect.HasArea() || rect.Position.X<=0 || rect.Position.Y<=0 || rect.End.X>=cell || rect.End.Y>=cell)
                    throw new InvalidOperationException($"Invalid atlas tile {roster[i].Id} {rect}");
                var margin = Math.Max(0,Math.Min(Math.Min(rect.Position.X,rect.Position.Y),
                    cell-Math.Max(rect.End.X,rect.End.Y))-2);
                int size = _size[i] = cell-2*margin;
                using var trimmed = tile.GetRegion(new Rect2I(margin,margin,size,size));
                _hulls[i] = new Batch(stage,ImageTexture.CreateFromImage(trimmed),i<2 ? 64 : 256,i<2 ? 1 : 2);
                GD.Print($"Baked {roster[i].Id} bounds={rect}");
            }
        }
        finally { atlas.QueueFree(); }
    }

    public void Present(FleetFrame frame, Design[] designs, V camera, V extent, float zoom, float extra, int selected)
    {
        Visible = 0;
        float pixel = 1/zoom;
        var safe = extent + new V(260);
        for (int i=0;i<frame.Units.Length;i++)
        {
            ref readonly var u = ref frame.Units[i];
            if (u.Hp <= 0) continue;
            var p = u.Position + extra * u.Velocity;
            var d = V.Abs(p - camera);
            if (d.X>safe.X || d.Y>safe.Y) continue;
            if (d.X<=extent.X && d.Y<=extent.Y) Visible++;
            int h = u.Design;
            V dir = new(MathF.Cos(u.Angle), MathF.Sin(u.Angle));
            Color color = u.Fleet<4 ? Blue : Red;
            float size = _size[h];
            _hulls[h].Add(p,dir,size,size,Colors.White);
            var ratio = Math.Clamp(u.Hp/designs[h].Health,0,1);
            float width = MathF.Max(h<2 ? 134 : 42, pixel*(h<2 ? 20 : 6));
            var y = p - V.UnitY * ((h<2 ? 160 : h<4 ? 41 : 30) + 4*pixel);
            _health.Add(y,V.UnitX,width+pixel*2,4*pixel,new Color(.01f,.04f,.07f,.83f));
            _health.Add(y - V.UnitX*(1-ratio)*width*.5f,V.UnitX,width*ratio,2*pixel,
                u.Fleet == selected ? new Color("91f6ff") : color);
            if (u.Velocity.LengthSquared() > 1000)
            {
                float wake = h<2 ? 66 : 20;
                _wakes.Add(p - dir*((h<2 ? 142 : h<4 ? 23 : 14)+wake*.5f),dir,
                    wake,MathF.Max(h<2 ? 13 : 4,pixel),new Color(.33f,.72f,1,.48f));
            }
        }
        for (int i=0;i<frame.Count;i++)
        {
            ref readonly var r = ref frame.Rounds[i];
            V d = V.Abs(r.Position-camera);
            if (d.X>safe.X || d.Y>safe.Y) continue;
            bool beam = r.Kind == RoundKind.Beam, missile = r.Kind == RoundKind.Missile;
            float len = beam ? 207 : missile ? 51 : 29;
            Color c = beam ? Beam : missile ? Missile : Tracer;
            var p = r.Position + r.Ray * (extra*r.Speed - len*.5f);
            if (beam || missile)
                _traces.Add(p,r.Ray,len*1.35f,Math.Max(pixel*2,beam ? 17 : 7),new Color(c,.28f));
            _traces.Add(p,r.Ray,len,Math.Max(pixel,beam ? 6 : 2),c);
        }
        foreach (ref readonly var flash in frame.Flashes.AsSpan())
        {
            float f = 1 - (frame.Tick-flash.Tick)/(flash.Kill ? 23f : 6f);
            if (flash.Tick<=0 || f<=0) continue;
            float s = (flash.Kill ? 85 : 17)*f;
            _traces.Add(flash.Position,V.UnitX,s,s*.33f,new Color(1,.63f,.37f,f));
            _traces.Add(flash.Position,V.UnitY,s*.68f,s*.23f,new Color(1,.96f,.82f,f));
            if (flash.Kill) for (int j=0;j<9;j++)
            {
                var dir = new V(MathF.Cos(j*.698f), MathF.Sin(j*.698f));
                _traces.Add(flash.Position + dir*(1-f)*94,dir,s*.4f,4,new Color(1,.57f,.44f,f));
            }
        }
        foreach (var batch in _hulls) batch.Flush();
        _health.Flush(); _traces.Flush(); _wakes.Flush();
    }
}
