using System;
using Godot;
using ProjectWar.Battle;
using Dict = Godot.Collections.Dictionary;
using V = System.Numerics.Vector2;

namespace ProjectWar.Fleet;

// The one scene bridge for all 199 non-player combatants. Step after the action
// controller, then publish one frame, independent of the display refresh rate.
public partial class GmDirector : Node2D
{
    private FleetBattle _battle = null!;
    private FleetFrame _frame = null!;
    private Camera2D _camera = null!;
    private FleetBatches? _batches;
    private GmTactics _tactics=null!;
    private V _offset;
    private V Local(Vector2 p) => new V(p.X,p.Y)-_offset;
    private static Vector2 Screen(V p) => new(p.X,p.Y);
    private ref FleetBattle.GroundSeat Seat(int i) => ref _battle._ground![i];

    public bool baked { get; private set; }
    public int count => _battle.Units.Length;
    public int pilot => _battle.Pilot;
    public int tick => _battle.Tick;
    public int fired => _battle.Fired;
    public int visible_units => _batches?.Visible ?? 0;
    public int losses(int team) => _battle.Losses[team];
    public int living(int team)
    {
        int n=0;
        for (int i=team*count/2;i<(team+1)*count/2;++i)
            if (_battle.Units[i].Hp > 0) n++;
        return n;
    }

    public async void setup(Camera2D camera,Godot.Collections.Array kits,Dict buff,int depth)
    {
        _camera=camera;
        _offset=new(Position.X,Position.Y);
        PhysicsInterpolationMode=PhysicsInterpolationModeEnum.Off;
        var roster=FleetCatalog.Read(p=>Godot.FileAccess.GetFileAsString("res://"+p),groundSquads:true);
        _battle=new FleetBattle(roster,200,groundSquads:true);
        _tactics=new GmTactics(_battle,depth);
        _battle.GroundActions=_tactics.Tick;
        _battle.PredictThreats=_tactics.Avoid;
        _tactics.Buff=new(Ticks(buff["duration"].AsDouble()),Ticks(buff["cooldown"].AsDouble()),
            buff["boostConsumptionMultiplier"].AsDouble(),buff["boostRecoveryMultiplier"].AsDouble());
        int[] blades=new int[kits.Count];
        for (int k=0;k<kits.Count;k++)
        {
            using var data=kits[k].AsGodotDictionary();
            blades[k]=data["blade_slot"].AsInt32();
            CompileKit(k+2,data);
        }
        for (int i=0;i<count;i++)
        {
            var u=_battle.Units[i];
            if (i<count/2 && i%3==2) u.Design=4;
            var design=roster[u.Design];
            u.Hp=design.Health;
            u.Shield=design.Shield;
            _battle.Units[i]=u;
            _battle.InitSeat(i);
        }
        _frame=new FleetFrame(_battle);
        GD.Print($"RTS loadouts GM {ammo(0)}/{stock(0)} beam {stock(2)} sub {Seat(0).Secondary.Feed} Zaku {ammo(100)}/{stock(100)}");
        if (DisplayServer.GetName() != "headless")
        {
            var renderer = new FleetBatches(this);
            try { await renderer.Bake(this,roster,blades:blades); }
            catch (Exception ex) { GD.PushError(ex.ToString()); return; }
            if (!IsInstanceValid(this) || !IsInsideTree()) return;
            _batches = renderer;
        }
        baked = true;
    }

    public override void _Process(double delta)
    {
        if (_batches == null) return;
        float zoom = _camera.Zoom.X;
        var half = GetViewportRect().Size / (zoom*2);
        _batches.Present(_frame,_battle.Designs,Local(_camera.GetScreenCenterPosition()),
            new V(half.X,half.Y),zoom,(float)Engine.GetPhysicsInterpolationFraction()*FleetBattle.Dt,
            -1,default,pilot);
    }

    public void draw_contacts(Control canvas, Rect2 map, Vector2 size)
    {
        Vector2 scale=map.Size/size;
        Rect2 clip=new(Vector2.Zero,canvas.Size);
        for (int i=0;i<count;i++)
        {
            if (i==pilot || hp_of(i)<=0) continue;
            Vector2 point=map.Position+position_of(i)*scale;
            if (!clip.Grow(-4).HasPoint(point)) continue;
            canvas.DrawCircle(point,2.1f,i<count/2 ? new Color(.32f,.8f,1) : new Color(1,.39f,.38f));
        }
    }

    public string counters() => $"checks={_battle.Forecasts} candidates={_battle.Candidates} rolls={_tactics.Evades} boosts={_tactics.Thrusts} swings={_tactics.Swings} chains={_tactics.Chains} contacts={_tactics.Contacts}/{_tactics.FinishHits} buffs={_tactics.Modifiers} sub={_battle.SubShots} beams={_battle.BeamShots} overheats={_battle.Overheats} breaks={_battle.Breaks}";
    public int incoming_stage(int i) => _battle.Incoming[i].Stage;
    public bool can_take(int i) => _battle.CanTake(i);
    public int kit(int i) => _battle.Units[i].Design-2;
    public int ammo(int i) => Seat(i).Primary.Feed.Rounds;
    public int stock(int i) => Seat(i).Primary.Feed.Reserve;
    public float reload_left(int i) => (float)Seat(i).Primary.Time.Reload;
    public float stun(int i) => Left(Seat(i).Stun);
    public float boost(int i) => (float)_tactics.States[i].Heat;
    public bool exhausted(int i) => _tactics.States[i].Exhausted;
    public Vector2 position_of(int i) => Screen(_battle.Units[i].Position+_offset);
    public Vector2 velocity_of(int i) => Screen(_battle.Units[i].Velocity);
    public float angle(int i) => _battle.Units[i].Angle;
    public float hp_of(int i) => _battle.Units[i].Hp;
    public float shield_of(int i) => _battle.Units[i].Shield;
    public int generation(int i) => _battle._ground![i].Generation;
    public int shots(int i) => _battle._ground![i].Shots;
    public float dp_of(int i) => _battle._ground![i].Dp;
    public float grace(int i) => Math.Max(0,_battle._ground![i].Grace-tick)*FleetBattle.Dt;
    public int nearest(Vector2 point,int team,float radius,float reach) =>
        _battle.Nearest(Local(point),team,radius,reach);

    public void sync_player(Vector2 p, Vector2 velocity, float facing, float hp, float shield, float dp, float immunity)
    {
        ref var unit = ref _battle.Units[pilot];
        unit.Position=Local(p);
        unit.Velocity=new V(velocity.X,velocity.Y);
        unit.Angle=facing;
        unit.Hp=hp;
        unit.Shield=shield;
        _battle._ground![pilot].Dp=dp;
        _battle._ground[pilot].Grace=tick+(int)MathF.Round(immunity*60);
    }

    public void advance()
    {
        _battle.Step();
        _frame.Copy(_battle);
    }
    public int incoming_count() => _battle.Incoming.Count;
    public Vector2 contact(int n) => Screen(_battle.Incoming[n].Contact+_offset);
    public Vector2 ray(int n) => Screen(_battle.Incoming[n].Direction);
    public void pilot_down()
    {
        _battle.Units[pilot].Hp=0;
        _battle.LoseGroundSeat(pilot);
    }
    public bool respawn_due() => _battle._ground![pilot].Spawn is >0 && _battle._ground[pilot].Spawn<=tick;
    public void revive() => _battle.Respawn(pilot);

    public Vector2 impact_point { get; private set; }
    public int hit_ray(Vector2 end, Vector2 direction, float travel, float damage, float dp, float remaining, float stress)
    {
        V dir = new(direction.X,direction.Y);
        V start=Local(end)-dir*travel;
        int hit=_battle.Intersect(start,dir,travel,out float t);
        if (hit<0 && _tactics.Avoid) _battle.Forecast(Local(end),dir,travel/FleetBattle.Dt,remaining,0);
        if (hit>=0)
        {
            V point=start+dir*t;
            impact_point=Screen(point+_offset);
            _battle.GroundHit(hit,point,dir,damage,dp,stress);
        }
        return hit;
    }
    public void hit_direct(int i, Vector2 direction,float damage,float dp,float stress) =>
        _battle.GroundHit(i,_battle.Units[i].Position,new V(direction.X,direction.Y),damage,dp,stress);
}
