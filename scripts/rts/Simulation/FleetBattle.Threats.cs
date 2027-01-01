using System;
using System.Numerics;

namespace ProjectWar.Fleet;

public sealed partial class FleetBattle
{
    internal int Forecasts, Candidates;
    internal bool PredictThreats;
    private const float Horizon = .24f;

    // Visit only the enemy cells swept by a short projected flight. The grid
    // is shared with separation, refreshed by the preceding motion commit.
    // Narrow phase uses relative velocity and returns the first blocker only.
    internal int Forecast(Vector2 origin, Vector2 ray, float speed, float left, int team)
    {
        if (speed <= 0 || left <= 0) return -1;
        Forecasts++;
        float end = Math.Min(Horizon,left/speed);
        Vector2 velocity = ray * speed, finish = origin + velocity * end;
        float pad = 40 + 650 * end; // hull radius and max lateral motion during this horizon
        int x0=X(Math.Min(origin.X,finish.X)-pad), x1=X(Math.Max(origin.X,finish.X)+pad);
        int y0=Y(Math.Min(origin.Y,finish.Y)-pad), y1=Y(Math.Max(origin.Y,finish.Y)+pad);
        int hit=-1;
        for (int y=y0; y<=y1; y++)
        for (int x=x0; x<=x1; x++)
        for (int i=_heads[y*Width+x]; i>=0; i=_next[i])
        {
            ref readonly var u=ref Units[i];
            if (u.Fleet/FriendlyWings==team || u.Hp<=0) continue;
            Candidates++;
            Vector2 separation=u.Position-origin, relative=velocity-u.Velocity;
            float closing=Vector2.Dot(separation,relative);
            if (closing<=0) continue;
            float v2=relative.LengthSquared(), radius=Designs[u.Design].Radius;
            float c=separation.LengthSquared()-radius*radius;
            float discriminant=closing*closing-c*v2;
            if (discriminant<0) continue;
            float time=Math.Max(0,(closing-MathF.Sqrt(discriminant))/v2);
            if (time>end || (time==end && hit>=0 && hit<i)) continue;
            hit=i;
            end=time;
        }
        if (hit<0 || hit==Pilot || end<.05f) return hit;
        ref var seat=ref _ground![hit];
        float arrives=Tick+end/Dt;
        if (seat.ThreatAt<=Tick || arrives<seat.ThreatAt)
        {
            seat.ThreatAt=arrives;
            seat.ThreatRay=ray;
        }
        return hit;
    }

}
