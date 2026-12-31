using Godot;
using System;
using System.Diagnostics;
using V = System.Numerics.Vector2;

namespace Thousand;

// This class is compiled only by the isolated benchmark project.
public partial class BatchStage : Node2D
{
    private Sim sim = null!;
    private SpriteStream blue = null!, red = null!, ground = null!, effects = null!;
    private int[] shots = null!, flashes = null!;
    private int peak;
    private int[] sparkAge = null!;
    private int[] sparkOwner = null!;
    private V[] sparks = null!;
    private int sparkIndex;
    private long simulation, presentation;
    private long frames, submitted;
    private bool showPlates;
    private int[] slots = Array.Empty<int>();
    private bool[] full = Array.Empty<bool>();
    private float[] distances = Array.Empty<float>();
    private int[] candidates = Array.Empty<int>();
    private float[] poseColumns = Array.Empty<float>();
    private int poseTick = -1;
    private long skeletonTransfers;

    // Reassign a small, fixed set of rig views only at 5 Hz. The two pools
    // stay separate so no slot ever has to rebuild a different model.
    public void rig_budget(int budget)
    {
        slots = new int[Math.Clamp(budget,0,sim.Count-1)];
        full = new bool[sim.Count];
        distances = new float[sim.Count];
        candidates = new int[sim.Count];
        poseColumns = new float[slots.Length * 8];
        PickRigs();
    }

    private void PickRigs()
    {
        if (slots.Length == 0) return;
        if (slots.Length == sim.Count-1)
        {
            for (int i=1;i<sim.Count;++i) { full[i]=true; slots[i-1]=i; }
            return;
        }
        // Slight hysteresis for active rigs. Selection never reaches the simulation.
        for (int i=1;i<sim.Count;++i)
        {
            distances[i-1] = V.DistanceSquared(sim.Pos[i],sim.Pos[0]) * (full[i] ? .80f : 1f);
            candidates[i-1]=i;
        }
        Array.Sort(distances,candidates,0,sim.Count-1);
        Array.Clear(full);
        int odd=0,even=1;
        for (int j=0;j<sim.Count-1 && (odd<slots.Length || even<slots.Length);++j)
        {
            int id = candidates[j];
            bool right = (id&1)!=0;
            int k = right ? odd : even;
            if (k>=slots.Length) continue;
            slots[k]=id;
            full[id]=true;
            if (right) odd+=2; else even+=2;
        }
    }

    // One native packed array transfer for all near rigs, once per display tick.
    public float[] rig_poses()
    {
        if (poseTick == sim.Tick) return Array.Empty<float>();
        poseTick = sim.Tick;
        skeletonTransfers+=slots.Length;
        for (int j=0;j<slots.Length;++j)
        {
            int i=slots[j];
            var row=poseColumns.AsSpan(j*8,8);
            row[0]=i; row[1]=sim.Pos[i].X; row[2]=sim.Pos[i].Y; row[3]=sim.Facing[i];
            row[4]=sim.Vel[i].LengthSquared()>1?1:0; row[5]=sim.Movement.Boosting[i]?1:0;
            row[6]=sim.Tick-shots[i]; row[7]=sim.Projectiles.Shield[i]>0?1:0;
        }
        return poseColumns;
    }

    public void setup(int count, int workers, Texture2D teamA, Texture2D teamB, bool plates)
    {
        sim = new(count,workers);
        sim.External = 0;
        sim.SustainRoster = true;
        sim.Manual[0] = true;
        sim.EquipTraining();
        shots = new int[count];
        flashes = new int[count];
        Array.Fill(shots,-60); Array.Fill(flashes,-60);
        sparks = new V[count*4];
        sparkOwner = new int[sparks.Length];
        sparkAge = new int[sparks.Length];
        Array.Fill(sparkAge,-60);
        showPlates = plates;
        var rig = GD.Load<Shader>("res://scripts/batch/pose.gdshader");
        var fx = GD.Load<Shader>("res://scripts/batch/effects.gdshader");
        ground = new SpriteStream(this,count,-2,null,fx);
        blue = new SpriteStream(this,count/2,0,teamA,rig);
        red = new SpriteStream(this,count/2,0,teamB,rig);
        effects = new SpriteStream(this,count*8,2,null,fx);
    }

    public void equip(int team, float[] data)
    {
        if (data.Length != 18 || data[4] <= 0 || data[6] <= 0 || data[8] <= 0)
            throw new ArgumentException("Invalid infantry profile");
        var spec = new Spec(data[0],data[1],data[2],data[3],data[4],data[5],(int)data[6],data[7],data[8],
            data[9],data[10],data[11],data[12],(int)data[13],data[14],data[17]);
        for (int i = team; i < sim.Count; i += 2)
            sim.Equip(i,spec,(int)data[15],data[16]);
    }

    public void cover(Vector2 min, Vector2 max) => sim.AddCover(min.X,min.Y,max.X,max.Y);

    public void shot(Vector2 position, Vector2 direction)
    {
        sim.ExternalShot = true;
        sim.ExternalMuzzle = new(position.X,position.Y);
        sim.ExternalDirection = new(direction.X,direction.Y);
    }

    public Vector2 spawn_point() => new(sim.Pos[0].X,sim.Pos[0].Y);

    public Vector4 tick(Vector2 position, Vector2 velocity, float facing)
    {
        long start = Stopwatch.GetTimestamp();
        var s = sim;
        s.Pos[0] = new V(position.X,position.Y);
        s.Vel[0] = new V(velocity.X,velocity.Y);
        s.Facing[0] = facing;
        if (s.Tick > 0 && s.Tick % 1200 == 0) s.Replenish();
        s.Step();
        var p = s.Projectiles;
        if (s.Tick%12==0 && slots.Length < s.Count-1) PickRigs();
        peak = Math.Max(peak,p.Count);
        for (int i=0;i<s.Count;++i) if (s.Shot[i]) shots[i] = s.Tick;
        for (int i=0;i<p.ImpactCount;++i)
        {
            flashes[p.Victim(i)] = s.Tick;
            sparks[sparkIndex] = p.ImpactPosition(i);
            sparkAge[sparkIndex] = s.Tick;
            sparkOwner[sparkIndex] = p.ShieldHit(i) ? 1 : 0;
            if (++sparkIndex == sparks.Length) sparkIndex = 0;
        }
        simulation += Stopwatch.GetTimestamp() - start;
        return new(s.Hp[0],p.Shield[0],s.Dp[0],s.Stun[0]);
    }

    public void present(float blend)
    {
        long start = Stopwatch.GetTimestamp();
        var s = sim;
        var p = s.Projectiles;
        int tick = s.Tick;
        for (int i=0;i<s.Count;++i)
        {
            if (s.Hp[i] <= 0) continue;
            var pos = tick == 0 || i == s.External ? s.Pos[i] : V.Lerp(s.NextPos[i],s.Pos[i],blend);
            var (sn,cs) = MathF.SinCos(s.Facing[i]);
            var axis = new V(cs,sn);
            if (i!=s.External) ground.Add(pos + new V(-4,-7),cs,sn,68,61,0,0);
            int fire = tick - shots[i];
            bool boosting = i == s.External ? s.Vel[i].LengthSquared() > 40000 : s.Movement.Boosting[i];
            if (i != s.External && !full[i])
            {
                int state = fire < 6 ? 3 : boosting ? 2 : s.Vel[i].LengthSquared() > 1 ? 1 : 0;
                float frequency = state == 3 ? 1f : state == 1 ? 0.2f : .125f;
                int cycle = state == 3 ? fire : (int)(tick*frequency+i*3) & 7;
                int row = state + (p.Shield[i] <= 0 ? 4 : 0);
                (s.Team[i]==0 ? blue : red).Add(pos,cs,sn,224,224,cycle,row,
                    MathF.Max(0,4-(tick-flashes[i]))*.095f);
            }
            if (boosting) effects.Add(pos-axis*45,cs,sn,45,20,3,1);
            if (fire < 3)
            {
                var muzzle = i == s.External ? s.ExternalMuzzle : pos+axis*s.Specs[i].Muzzle+new V(-sn,cs)*s.Specs[i].MuzzleSide;
                effects.Add(muzzle,cs,sn,29,19,2,1f-fire*.29f);
            }
            if (showPlates && s.Team[i]==0 && i != s.External)
                effects.Add(pos+new V(0,-50),1,0,56,6,4,1);
        }
        for (int i=0; i<p.Count; ++i)
        {
            V v = p.Velocity(i);
            V axis = V.Normalize(v);
            effects.Add(p.Position(i) - axis*13,axis.X,axis.Y,40,5,1,1);
        }
        for (int i=0;i<sparks.Length;++i)
        {
            int age = tick - sparkAge[i];
            if (age>=6) continue;
            float r=22+age*3;
            effects.Add(sparks[i],.866f,.5f,r,r,2,1-age/6f,sparkOwner[i]);
        }
        ground.Commit(); blue.Commit(); red.Commit(); effects.Commit();
        submitted += s.Count-1-slots.Length;
        ++frames;
        presentation += Stopwatch.GetTimestamp()-start;
    }

    public int count_visible()
    {
        int visible = 0;
        for (int i=0;i<sim.Count;++i)
            if (sim.Hp[i] > 0 && V.Clamp(sim.Pos[i],sim.Min,sim.Max) == sim.Pos[i]) ++visible;
        return visible;
    }

    public int steps() => sim.Tick;

    public Godot.Collections.Dictionary totals()
    {
        var s = sim;
        var p = s.Projectiles;
        double Ms(long t) => t*1000d/Stopwatch.Frequency;
        return new Godot.Collections.Dictionary
        {
            ["steps"]=s.Tick, ["emitted"]=p.Fired, ["hits"]=p.Hits, ["dropped"]=p.Dropped,
            ["decisions"]=s.Orders.Decisions, ["peak"]=peak, ["current"]=p.Count,
            ["frames"]=frames, ["rig_transfers"]=skeletonTransfers, ["submitted"]=submitted,
            ["world"]=Ms(simulation), ["display"]=Ms(presentation),
            ["ai"]=Ms(s.ThinkTime), ["move"]=Ms(s.MotionTime),
            ["weapons"]=Ms(s.TriggerTime), ["projectiles"]=Ms(s.BallisticTime),
            ["contacts"]=s.Movement.Contacts, ["boost"]=s.Movement.BoostTicks,
            ["reloads"]=s.Orders.Reloads
        };
    }
}
