using Godot;
using ProjectWar.Battle;
using System;
using System.Threading.Tasks;
using System.Collections.Generic;
using V = System.Numerics.Vector2;

namespace ProjectWar.Fleet;

// Only the scene thread touches this adapter. Bake each assembled loadout once,
// including its weapon layers, then submit one transform buffer per hull type.
internal sealed class FleetBatches
{
    private sealed class Batch
    {
        private static readonly Aabb WorldBounds = new(
            -FleetBattle.Bounds.X-512,-FleetBattle.Bounds.Y-512,-1,
            2*FleetBattle.Bounds.X+1024,2*FleetBattle.Bounds.Y+1024,2);
        private readonly MultiMesh _mesh;
        private int _used;
        private float[] _buffer;
        internal Batch(Node2D parent, Texture2D texture, int count, int z)
        {
            _buffer = new float[12*count];
            _mesh = new MultiMesh {
                TransformFormat = MultiMesh.TransformFormatEnum.Transform2D,
                // Instances arrive in raw world-space buffers. The default bounds
                // can reject a whole texture batch when zoomed away from (0,0).
                CustomAabb = WorldBounds,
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
            // QuadMesh UV v=0 is at local +Y. Mirror this axis to match Sprite2D
            // and the SubViewport bake (a muzzle at the top points forward).
            width=-width;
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

    // Only changeable layers leave the baked hull. One batch per texture and depth,
    // shared across every instance, never a node per gun or per ship.
    private readonly record struct Part(Batch Batch, int Station, V Offset, V Size, V ArtAxis, int BrokenMask);
    private V[] _axes=Array.Empty<V>(), _bearings=Array.Empty<V>();
    private FleetFrame? _poseFrame;
    private int _poseTick=-1;
    private static readonly V[] Ring = BuildRing(12), Fragments = BuildRing(9);
    private static V[] BuildRing(int n)
    {
        var result = new V[n];
        for (int i=0;i<n;i++) result[i]=Direction(i*(MathF.Tau/n));
        return result;
    }
    private readonly Dictionary<(Texture2D,int), Batch> _partBatches = new();
    private readonly Part[][] _parts = new Part[8][];
    private readonly Batch[] _hulls = new Batch[8];
    private readonly int[] _size = new int[8];
    private readonly V[][] _engines = new V[8][];
    private readonly Batch _traces, _health, _wakes, _glow;
    public int Visible { get; private set; }
    private static readonly Color Blue = new("62dbff"), Red = new("ff796e"),
        Tracer = new("ffe3a4"), Missile = new("ffad6a"), Beam = new("ff91c1"),
        Gold = new("ffe777"), Disabled = new("534850"), Highlight = new("91f6ff");

    public FleetBatches(Node2D stage)
    {
        var image = Image.CreateEmpty(1,1,false,Image.Format.Rgba8);
        image.Fill(Colors.White);
        var white = ImageTexture.CreateFromImage(image);
        // A shared falloff map for engine plumes and the softer beam envelope.
        var light = new GradientTexture2D {
            Width=64, Height=16, Fill=GradientTexture2D.FillEnum.Radial,
            FillFrom=new Vector2(.5f,.5f), FillTo=new Vector2(1,.5f),
            Gradient=new Gradient {
                Offsets=new float[] { 0,.27f,.65f,1 },
                Colors=new[] { Colors.White, new Color(1,1,1,.78f),new Color(1,1,1,.21f),new Color(1,1,1,0) }
            }
        };
        _wakes = new Batch(stage,light,1024,0);
        _glow = new Batch(stage,light,1024,3);
        _traces = new Batch(stage, white, 2048, 3);
        _health = new Batch(stage, white, 1024, 4);
    }

    private static V Rotate(V a, V b) => new(a.X*b.X-a.Y*b.Y,a.X*b.Y+a.Y*b.X);
    private static V Direction(float angle) => new(MathF.Cos(angle),MathF.Sin(angle));

    private void ExtractParts(Node2D stage, Node2D model, Design spec, int h, bool breakable)
    {
        var moving = new List<Part>();
        using var sprites = model.Get("sprites").AsGodotDictionary();
        using var layers = model.Get("layer_specs").AsGodotDictionary();
        foreach (var entry in sprites)
        {
            var sprite = entry.Value.As<Sprite2D>();
            if (!sprite.Visible || sprite.Texture==null) continue;
            using var layer = layers[entry.Key].AsGodotDictionary();
            int station=-1, z=2, mask=0;
            Vector2 offset;
            float rotation;
            if (h<2)
            {
                string bone = layer["bone"].AsString();
                station = Array.FindIndex(spec.Guns, m=>m.Bone==bone);
                if (station<0) continue;
                if (spec.Guns[station].BelowHull) z=0;
                offset = Vector2.Zero;
                if (layer.TryGetValue("offset",out var transform))
                {
                    using var delta = transform.AsGodotDictionary();
                    if (delta.TryGetValue("y",out var ahead)) offset.X=ahead.AsSingle();
                    if (delta.TryGetValue("x",out var right)) offset.Y=right.AsSingle();
                }
                rotation = Mathf.Pi/2 + (layer.TryGetValue("rotation",out var a) ? Mathf.DegToRad(a.AsSingle()) : 0);
            }
            else
            {
                if (entry.Key.AsString().Equals("Shield",StringComparison.OrdinalIgnoreCase) && spec.Shield>0)
                    z=3;
                else
                {
                    if (!breakable) continue;
                    // Only a damaged unit needs individual sprite batches. Healthy
                    // seats stay on the single baked quad regardless of rig size.
                    station=-2;
                    z=Math.Clamp(sprite.ZIndex,-32,2);
                    string bone=layer.TryGetValue("bone",out var value) ? value.AsString() : "";
                    mask=1 << (int)PartRules.Layer(entry.Key.AsString(),bone);
                }
                offset = (sprite.Position+(sprite.Offset*sprite.Scale).Rotated(sprite.Rotation))*model.Scale;
                rotation = sprite.Rotation;
            }
            Texture2D texture = sprite.Texture;
            if (!_partBatches.TryGetValue((texture,z),out var batch))
            {
                batch = new Batch(stage,texture,128,z);
                _partBatches.Add((texture,z),batch);
            }
            Vector2 size = texture.GetSize()*sprite.Scale*model.Scale;
            if (sprite.FlipH) size.X = -size.X;
            if (sprite.FlipV) size.Y = -size.Y;
            moving.Add(new Part(batch,station,new(offset.X,offset.Y),new(size.X,size.Y),Direction(rotation),mask));
            if (station!=-2) sprite.Hide();
        }
        int expected = h<2 ? Array.FindAll(spec.Guns,m=>m.HasSprite).Length : spec.Shield>0 ? 1 : 0;
        if (moving.FindAll(p=>p.Station!=-2).Count!=expected)
            throw new InvalidOperationException($"{spec.Id} has {moving.Count} dynamic layers, expected {expected}");
        _parts[h] = moving.ToArray();
        GD.Print($"Rig {spec.Id} parts={moving.Count} stations={spec.Guns.Length} shield={spec.Shield}");
    }

    private static V[] EnginePorts(string id, Image tile)
    {
        // Transverse offsets identify the engines in the source art. The rear
        // edge is sampled once from the actual scaled, assembled hull.
        int[] offsets = id switch
        {
            "PegasusClass" => new[] { -55,55 },
            "MusaiClass" => new[] { -48,48 },
            "ChivvayClass" => new[] { -39,39 },
            _ => new[] { 0 }
        };
        int half=tile.GetWidth()/2;
        var ports=new V[offsets.Length];
        for (int n=0;n<offsets.Length;n++)
        {
            int y=half+offsets[n];
            int x=0;
            while (x<half && tile.GetPixel(x,y).A<.5f) x++;
            ports[n]=new V(x-half+2,offsets[n]);
        }
        return ports;
    }

    public async Task Bake(Node2D stage, Design[] roster, int[]? blades = null)
    {
        bool groundOnly = blades != null;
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
            for (int i=groundOnly ? 2 : 0;i<(groundOnly ? 8 : roster.Length);i++)
            {
                var spec = roster[groundOnly && i>=5 ? i-3 : i];
                var model = script.New().As<Node2D>();
                using var config = new Godot.Collections.Dictionary {
                    ["unit"] = spec.Id, ["kit"] = spec.Kit, ["shield"] = true, ["module"] = 0, ["primary"] = 0
                };
                model.Set("model", catalog.Call("model",config));
                model.Set("weapon_slot",groundOnly && i>=5 ? blades![i-5] : spec.Slot);
                int tileIndex=groundOnly ? i-2 : i;
                model.Position = new Vector2(tileIndex%3+.5f,tileIndex/3+.5f) * cell;
                atlas.AddChild(model);
                model.Call("update_pose",0.0);
                // gm_visual normally applies the action camera's 4.16x ship expansion.
                // The tactical view works in authored mount coordinates.
                model.Scale = Vector2.One * (groundOnly ? 2.6f : i < 2 ? 1f : i < 4 ? 1.55f : .8f);
                model.SetProcess(false);
                ExtractParts(stage,model,spec,i,groundOnly);
            }
            for (int i=0;i<3;i++)
                await stage.ToSignal(RenderingServer.Singleton,RenderingServer.SignalName.FramePostDraw);
            using var source = atlas.GetTexture().GetImage();
            for (int i=groundOnly ? 2 : 0;i<(groundOnly ? 8 : roster.Length);i++)
            {
                int unit=groundOnly && i>=5 ? i-3 : i;
                int tileIndex=groundOnly ? i-2 : i;
                Vector2I corner = new(tileIndex%3 * cell, tileIndex/3 * cell);
                using var tile = source.GetRegion(new Rect2I(corner,new Vector2I(cell,cell)));
                _engines[i]=EnginePorts(roster[unit].Id,tile);
                Rect2I rect = tile.GetUsedRect();
                if (!rect.HasArea() || rect.Position.X<=0 || rect.Position.Y<=0 || rect.End.X>=cell || rect.End.Y>=cell)
                    throw new InvalidOperationException($"Invalid atlas tile {roster[unit].Id} {rect}");
                var margin = Math.Max(0,Math.Min(Math.Min(rect.Position.X,rect.Position.Y),
                    cell-Math.Max(rect.End.X,rect.End.Y))-2);
                int size = _size[i] = cell-2*margin;
                using var trimmed = tile.GetRegion(new Rect2I(margin,margin,size,size));
                _hulls[i] = new Batch(stage,ImageTexture.CreateFromImage(trimmed),i<2 ? 64 : 256,i<2 ? 1 : 2);
                GD.Print($"Baked {roster[unit].Id} bounds={rect}");
            }
        }
        finally { atlas.QueueFree(); }
    }

    private void UpdateAxes(FleetFrame frame, Design[] designs)
    {
        if (_poseFrame==frame && _poseTick==frame.Tick) return;
        _poseFrame=frame;
        _poseTick=frame.Tick;
        if (_axes.Length!=frame.Units.Length) _axes=new V[frame.Units.Length];
        if (_bearings.Length!=frame.Guns.Length) _bearings=new V[frame.Guns.Length];
        for (int i=0;i<_axes.Length;i++)
        {
            ref readonly var u=ref frame.Units[i];
            if (u.Hp<=0) continue;
            _axes[i]=Direction(u.Angle);
            if (u.Design>=2) continue;
            var mounts=designs[u.Design].Guns;
            for (int j=0;j<mounts.Length;j++)
                _bearings[u.FirstGun+j]=Direction(u.Angle+mounts[j].Rest+frame.Guns[u.FirstGun+j].Traverse);
        }
    }

    public void Present(FleetFrame frame, Design[] designs, V camera, V extent, float zoom, float extra, int selected, Rect2 panel, int pilot = -1)
    {
        UpdateAxes(frame,designs);
        Visible = 0;
        float pixel = 1/zoom;
        var safe = extent + new V(260);
        for (int i=0;i<frame.Units.Length;i++)
        {
            ref readonly var u = ref frame.Units[i];
            if (i == pilot || u.Hp <= 0) continue;
            var p = u.Position + extra * u.Velocity;
            var d = V.Abs(p - camera);
            if (d.X>safe.X || d.Y>safe.Y) continue;
            if (d.X<=extent.X && d.Y<=extent.Y)
            {
                V screen = (p-camera+extent)*zoom;
                if (!panel.HasPoint(new Vector2(screen.X,screen.Y+FleetArena.Header))) Visible++;
            }
            int h = u.Design;
            V dir = _axes[i];
            Color color = u.Fleet<4 ? Blue : Red;
            bool boost=false;
            int broken=0;
            if (frame.Ground != null)
            {
                ref readonly var status=ref frame.Ground[i];
                boost=status.Powered;
                if (status.EvadeUntil>frame.Tick)
                    dir=Rotate(dir,Direction((status.EvadeUntil-frame.Tick)*MathF.Tau/42f));
                broken=status.Broken;
                if (status.BuffEnd>frame.Tick && zoom>.22f)
                    _glow.Add(p-dir*22,dir,46,58,new Color(Highlight,.37f));
                if (status.Swinging)
                {
                    h+=3;
                    float age=frame.Tick-status.StageStart+extra/FleetBattle.Dt;
                    float fraction=age/Math.Max(1,status.SwingUntil-status.StageStart);
                    float swing=Math.Clamp((fraction-.35f)*5,-1,1)*(status.Stage%2==0 ? -1 : 1);
                    dir=Rotate(dir,Direction(swing*.92f));
                    if (MathF.Abs(swing)<1 && zoom>.18f)
                        _glow.Add(p+dir*68,dir,108,16,new Color(u.Design==3 ? Missile : Beam,.72f));
                }
            }
            float size = _size[h];
            if (broken==0) _hulls[h].Add(p,dir,size,size,Colors.White);
            foreach (ref readonly var part in _parts[h].AsSpan())
            {
                V origin=p, heading=dir;
                Color tint = Colors.White;
                if (part.Station>=0)
                {
                    int gun = u.FirstGun+part.Station;
                    var spec = designs[h].Guns[part.Station];
                    origin += Rotate(dir,spec.Pivot);
                    heading = _bearings[gun];
                    ref readonly var pose = ref frame.Guns[gun];
                    if (pose.Damage>=1) tint = Disabled;
                    else if (pose.ShotTick>0 && frame.Tick-pose.ShotTick<4 && zoom>.16f)
                    {
                        V muzzle=origin+Rotate(heading,pose.Port);
                        Color flash=spec.Kind==RoundKind.Beam ? spec.Yellow ? Gold : Beam : Tracer;
                        float decay = 1-(frame.Tick-pose.ShotTick+extra/FleetBattle.Dt)*.25f;
                        float core=Math.Max(4*pixel,21)*decay;
                        _traces.Add(muzzle,heading,core*1.5f,core*.6f,new Color(flash,.6f));
                        _traces.Add(muzzle,heading,core*.7f,core*.35f,Colors.White);
                    }
                }
                else if (part.Station==-2)
                {
                    if (broken==0 || (part.BrokenMask & broken)!=0) continue;
                }
                else if (u.Shield<=0) continue;
                part.Batch.Add(origin+Rotate(heading,part.Offset),Rotate(heading,part.ArtAxis),
                    part.Size.X,part.Size.Y,tint);
            }
            var ratio = Math.Clamp(u.Hp/designs[u.Design].Health,0,1);
            float width = MathF.Max(h<2 ? 134 : 42, pixel*(h<2 ? 20 : 6));
            var y = p - V.UnitY * ((h<2 ? 160 : pilot >= 0 ? 68 : h<4 ? 41 : 30) + 4*pixel);
            _health.Add(y,V.UnitX,width+pixel*2,4*pixel,new Color(.01f,.04f,.07f,.83f));
            _health.Add(y - V.UnitX*(1-ratio)*width*.5f,V.UnitX,width*ratio,2*pixel,
                u.Fleet == selected ? Highlight : color);
            if (u.Shield>0 && zoom>=.22f)
            {
                float shield = u.Shield/designs[u.Design].Shield;
                _health.Add(y+V.UnitY*(3*pixel)-V.UnitX*(1-shield)*width*.5f,V.UnitX,width*shield,pixel,Gold);
            }
            float speed=V.Dot(u.Velocity,dir);
            if (boost || (frame.Ground==null && speed>12))
            {
                float thrust=boost ? 1 : Math.Min(1,speed/designs[h].Speed);
                float wake=(h<2 ? 55 : 18)*(.4f+.6f*thrust);
                float widthPx=MathF.Max(h<2 ? 21 : 6,2*pixel);
                foreach (V nozzle in _engines[h])
                {
                    V port=p+Rotate(dir,nozzle);
                    _wakes.Add(port-dir*(wake*.3f),dir,wake*1.6f,widthPx*1.25f,new Color(.25f,.62f,1,.72f*thrust));
                    _wakes.Add(port-dir*(wake*.09f),dir,wake*.83f,widthPx*.63f,new Color(.75f,.95f,1,thrust));
                }
            }
        }
        for (int i=0;i<frame.Count;i++)
        {
            ref readonly var r = ref frame.Rounds[i];
            V d = V.Abs(r.Position-camera);
            if (d.X>safe.X || d.Y>safe.Y) continue;
            bool beam = r.Kind == RoundKind.Beam, missile = r.Kind == RoundKind.Missile;
            float len = beam ? 207 : missile ? 51 : 29;
            Color c = beam ? r.Yellow ? Gold : Beam : missile ? Missile : Tracer;
            var p = r.Position + r.Ray * (extra*r.Speed - len*.5f);
            if (beam || missile)
                _glow.Add(p,r.Ray,len*1.55f,Math.Max(pixel*4,beam ? 33 : 10),new Color(c,.63f));
            _traces.Add(p,r.Ray,len,Math.Max(pixel,beam ? 6 : 2),c);
        }
        foreach (ref readonly var flash in frame.Flashes.AsSpan())
        {
            float f = 1 - (frame.Tick-flash.Tick+extra/FleetBattle.Dt)/(flash.Kill ? 23f : flash.Radius>0 || flash.Broken ? 13f : 6f);
            if (flash.Tick<=0 || f<=0) continue;
            var dist = V.Abs(flash.Position-camera);
            if (dist.X>safe.X || dist.Y>safe.Y) continue;
            float s = (flash.Kill ? 85 : flash.Broken ? 62 : 17)*f;
            var hue = flash.Block ? Blue : Missile;
            _traces.Add(flash.Position,V.UnitX,s,s*.33f,new Color(hue,f));
            if (flash.Radius>0)
            {
                float extentRadius=flash.Radius*(1-f*f);
                for (int j=0;j<12;j++)
                {
                    V dir = Ring[j];
                    _traces.Add(flash.Position+dir*extentRadius,new V(-dir.Y,dir.X),
                        extentRadius*.52f,MathF.Max(2,pixel),new Color(hue,f*.68f));
                }
            }
            _traces.Add(flash.Position,V.UnitY,s*.68f,s*.23f,new Color(1,.96f,.82f,f));
            if (flash.Kill || flash.Broken) for (int j=0;j<9;j++)
            {
                var dir = Fragments[j];
                _traces.Add(flash.Position + dir*(1-f)*94,dir,s*.4f,4,new Color(1,.57f,.44f,f));
            }
        }
        foreach (var batch in _partBatches.Values) batch.Flush();
        foreach (var batch in _hulls) batch?.Flush();
        _health.Flush(); _traces.Flush(); _wakes.Flush(); _glow.Flush();
    }
}
