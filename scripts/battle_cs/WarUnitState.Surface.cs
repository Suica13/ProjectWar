using Godot;
using System;
using GDictionary = Godot.Collections.Dictionary;

namespace ProjectWar.Battle;

/// <summary>One immutable collision/terrain snapshot per battle, shared by authority
/// and prediction. Region-based shorelines can cut through a raster cell.</summary>
internal sealed class BattleSurface
{
    internal readonly double Shallow, HighAir;
    private readonly int _columns, _rows;
    private readonly double _width, _height, _cell;
    private readonly string _water, _forest, _mountain;
    private readonly Rect2[] _wet, _dry;
    private readonly float[] _floor;
    internal bool HasRelief => _floor.Length > 0;
    internal bool HasWater { get; }
    internal bool Variable => _water.Length + _forest.Length + _mountain.Length + _wet.Length > 0;

    internal BattleSurface(GDictionary map, GodotObject? relief, double shallow, double highAir)
    {
        Shallow = shallow;
        HighAir = highAir;
        _columns = Value(map,"columns").AsInt32();
        _rows = Value(map,"rows").AsInt32();
        _width = Math.Max(1, Value(map,"tileWidth").AsDouble());
        _height = Math.Max(1, Value(map,"tileHeight").AsDouble());
        _water = map.TryGetValue("waterTileMask", out var waterTileMask) ? waterTileMask.AsString() : "";
        _forest = map.TryGetValue("forestTileMask", out var forestTileMask) ? forestTileMask.AsString() : "";
        _mountain = map.TryGetValue("mountainTileMask", out var mountainTileMask) ? mountainTileMask.AsString() : "";
        _wet = Regions(map, "waterRegions");
        _dry = Regions(map, "dryRegions");
        HasWater = _water.Length == 0 ? _wet.Length > 0 : _water.Contains('1');
        _cell = relief?.Get("cell").AsDouble() ?? _width;
        _floor = relief?.Get("heights").AsFloat32Array() ?? [];
    }

    private static Variant Value(GDictionary map, string key) =>
        map.TryGetValue(key, out var result) ? result : default;

    private static Rect2[] Regions(GDictionary map, string key)
    {
        if (!map.TryGetValue(key, out var raw)) return [];
        var list = raw.AsGodotArray();
        var areas = new Rect2[list.Count];
        for (int i = 0; i < areas.Length; i++)
        {
            var rect = list[i].AsGodotDictionary();
            areas[i] = new Rect2(rect["x"].AsSingle(), rect["y"].AsSingle(),
                rect["width"].AsSingle(), rect["height"].AsSingle());
        }
        return areas;
    }

    internal float Ground(Vector2 p)
    {
        int x = Math.Clamp((int)Math.Floor(p.X / _cell), 0, _columns - 1);
        int y = Math.Clamp((int)Math.Floor(p.Y / _cell), 0, _rows - 1);
        return _floor[y * _columns + x];
    }

    private static bool Inside(Rect2[] regions, Vector2 point)
    {
        foreach (var region in regions)
            if (region.HasPoint(point)) return true;
        return false;
    }

    private Vector2I Tile(Vector2 p) => new((int)Math.Floor(p.X / _width), (int)Math.Floor(p.Y / _height));
    private int TileIndex(Vector2I cell) => (uint)cell.X < (uint)_columns && (uint)cell.Y < (uint)_rows
        ? cell.Y * _columns + cell.X : -1;

    internal bool WaterAt(Vector2 p) => HasWater && (_water.Length == 0
        ? Inside(_wet, p) && !Inside(_dry, p)
        : Marked(_water, TileIndex(Tile(p))));

    internal void Sample(WarUnitState seat, Vector2 p, ref Vector2I last)
    {
        if (_water.Length == 0)
            seat.terrain_water = WaterAt(p);
        var cell = Tile(p);
        if (last == cell) return;
        last = cell;
        int i = TileIndex(cell);
        if (_water.Length != 0) seat.terrain_water = Marked(_water, i);
        seat.terrain_kind = Marked(_mountain, i) ? "mountain" : Marked(_forest, i) ? "forest" : "ground";
    }

    private static bool Marked(string mask, int i) => (uint)i < (uint)mask.Length && mask[i] == '1';
}

public partial class WarUnitState
{
    // Only deployments atop an HQ need exceptions. Movement and the
    // projectile ray use the same list until the rider clears each wall.
    private System.Collections.Generic.List<(PhysicsBody2D Body, Rect2 Area)>? _roof;
    public bool leaving_roof => _roof is { Count: > 0 };

    public void allow_roof_exit(PhysicsBody2D structure, Rect2 wall)
    {
        _roof ??= new();
        foreach (var entry in _roof)
            if (entry.Body == structure) return;
        Body.AddCollisionExceptionWith(structure);
        _roof.Add((structure, wall.Grow(40)));
    }

    public void append_roof_exclusions(Godot.Collections.Array<Rid> exclude)
    {
        if (_roof == null) return;
        foreach (var entry in _roof)
            if (GodotObject.IsInstanceValid(entry.Body)) exclude.Add(entry.Body.GetRid());
    }

    internal void CheckRoof(Vector2 position)
    {
        if (_roof == null) return;
        for (int i = _roof.Count - 1; i >= 0; --i)
        {
            var (building, area) = _roof[i];
            if (GodotObject.IsInstanceValid(building))
            {
                if (area.HasPoint(position)) continue;
                Body.RemoveCollisionExceptionWith(building);
            }
            _roof.RemoveAt(i);
        }
    }

    private BattleSurface _surface = null!;
    private Vector2I _tile;
    private Vector2 _samplePoint;
    public bool terrain_water { get; set; }
    public bool over_water { get; set; }
    public double vertical_speed { get; set; }
    public double landing_peak { get; set; } = 1;
    public double environment_visual_height { get; set; } = double.NaN;
    public bool cliff_fall { get; set; }
    public double cliff_altitude { get; set; }
    public bool silhouette { get; set; }
    public int water_shader_depth { get; set; }
    internal bool NeedsSurface => _surface.HasRelief || silhouette || elevation < 1 || water_shader_depth != 0;

    public void bind_surface(WarBattleSimulation? battle, GDictionary map, double shallow, double highAir)
    {
        _surface = battle?.Surface ?? new BattleSurface(map, _terrain, shallow, highAir);
        if (battle != null) battle.Surface = _surface;
        _samplePoint = Vector2.Inf;
        _tile = new Vector2I(int.MinValue, int.MinValue);
        terrain_water = false;
        terrain_kind = "ground";
        variable_terrain = _surface.Variable;
    }

    public void sample_terrain() => Sample(Body.Position);
    private void Sample(Vector2 p)
    {
        if (_samplePoint == p) return;
        _samplePoint = p;
        _surface.Sample(this, p, ref _tile);
    }

    // Apply terrace contact immediately, before committing this actor to the
    // spatial grid. Remote-owner movement uses this same entry point.
    public void after_move(Vector2 start)
    {
        Vector2 p = Body.Position;
        if (p == start || !_surface.HasRelief) return;
        double prev = _surface.Ground(start), next = _surface.Ground(p);
        if (prev == next) return;
        double step = -_surface.Shallow;
        double altitude = cliff_fall ? cliff_altitude : Math.Max(0, prev) + elevation - 1;
        bool air = mount_info.Count != 0 || flying || _motor.Flies;
        if (!air && next - prev > step && (!boosting || next - altitude > step))
        {
            Vector2 y = new(start.X, p.Y), x = new(p.X, start.Y);
            if (_surface.Ground(y) <= prev + step)
            {
                Body.Position = y;
                Body.Velocity = new Vector2(0, Body.Velocity.Y);
            }
            else if (_surface.Ground(x) <= prev + step)
            {
                Body.Position = x;
                Body.Velocity = new Vector2(Body.Velocity.X, 0);
            }
            else
            {
                Body.Position = start;
                Body.Velocity = default;
            }
            return;
        }
        if (!air && !cliff_fall && Math.Abs(prev - next) <= step) return;
        cliff_fall = !air && altitude - next > step;
        if (cliff_fall) cliff_altitude = altitude;
        else
        {
            elevation = Math.Max(next, altitude) - Math.Max(0, next) + 1;
            vertical_speed = 0;
        }
    }

    private void Fall(double dt, double ground)
    {
        bool glide = boosting && stun_remaining <= 0 && !submerged;
        vertical_speed = Math.Max(-48, vertical_speed - dt * (glide ? 13 : 72));
        double hover = glide ? 4 : 0;
        cliff_altitude = Math.Max(ground + hover, cliff_altitude + vertical_speed * dt);
        elevation = Math.Min(cliff_altitude, hover) + 1;
        if (cliff_altitude > ground + hover) return;
        cliff_fall = false;
        vertical_speed = 0;
    }

    private static readonly StringName FeedbackSignal = "feedback", HeightScale = "scale_at_height";
    // Surface events precede this unit's weapon notifications. Keep their
    // data until the ordered dispatch pass, even if another row lands first.
    private bool _waterEvent;
    private double _landingEvent = -1;
    internal void DispatchSurface()
    {
        if (_waterEvent)
        {
            _waterEvent = false;
            Body.EmitSignal(FeedbackSignal, Body, "waterTransition", new GDictionary());
        }
        if (_landingEvent < 0) return;
        double height = _landingEvent;
        _landingEvent = -1;
        Body.EmitSignal(FeedbackSignal, Body, "landing", new GDictionary { ["height"] = height });
    }

    public void resolve_height(double delta)
    {
        ResolveHeight(delta, Body.Position);
        DispatchSurface();
    }

    private void ResolveHeight(double delta, Vector2 p)
    {
        if (variable_terrain) Sample(p);
        over_water = terrain_water;
        double ground = _surface.HasRelief ? _surface.Ground(p) : over_water ? _surface.Shallow : 0;
        double floor = Math.Min(0, ground) + 1;
        double target = floor + (boosting && stun_remaining <= 0 && !_motor.IsTank ? 4 : 0);
        bool mounted = mount_info.Count != 0;
        bool air = mounted || ((flying || _motor.Flies) && stun_remaining <= 0);
        double previous = elevation;
        bool falling = cliff_fall;
        if (!mounted && !falling && !in_space && !over_water && !submerged &&
            previous == target && environment_visual_height == previous &&
            !flying && !_motor.Flies && Body.CollisionMask == 3)
        {
            vertical_speed = 0;
            if (target == 1) landing_peak = 1;
            return;
        }

        landing_peak = Math.Max(landing_peak, previous);
        if (in_space) vertical_speed = 0;
        else if (air)
        {
            target = mounted ? mount_info["vehicleController"].AsGodotDictionary()["flightHeight"].AsDouble()
                : flying ? FlightHeight : _motor.CruiseHeight;
            if (_surface.HasRelief)
            {
                cliff_fall = false;
                target = _surface.HighAir - Math.Max(0, ground) + 1;
            }
            vertical_speed = 0;
            elevation += Math.Clamp(target - previous, -80 * delta, 45 * delta);
        }
        else if (falling)
        {
            landing_peak = Math.Max(landing_peak, cliff_altitude - ground + floor);
            Fall(delta, ground);
        }
        else if (over_water && (previous < floor || submerged))
        {
            vertical_speed = 0;
            elevation = Mathf.MoveToward(previous, floor, 45 * delta);
        }
        else if (over_water)
        {
            vertical_speed = Math.Max(-35, vertical_speed - 30 * delta);
            elevation = Math.Max(floor, previous + vertical_speed * delta);
            if (elevation == floor) vertical_speed = 0;
        }
        else
        {
            vertical_speed = 0;
            elevation += Math.Clamp(target - previous, -80 * delta, 45 * delta);
        }

        bool wet = over_water && elevation <= _surface.Shallow * 0.5;
        _waterEvent = wet != submerged;
        submerged = wet;
        if ((previous > floor || falling) && !cliff_fall && elevation == floor && !wet && !in_space)
            _landingEvent = Math.Max(0, landing_peak - floor);
        if (!cliff_fall && elevation <= floor) landing_peak = floor;
        if (environment_visual_height != elevation)
        {
            environment_visual_height = elevation;
            _displayNode.Position = new Vector2(_displayNode.Position.X, -(float)elevation);
            if (!_surface.HasRelief) _displayNode.Scale = Vector2.One * _displayNode.Call(HeightScale, elevation).AsSingle();
        }
        uint mask = mounted ? 4u : in_space ? 1u : air ? 2u : 3u;
        if (mounted && Body.CollisionLayer != 4) Body.CollisionLayer = 4;
        if (Body.CollisionMask != mask) Body.CollisionMask = mask;
    }
}
