using System;
using System.Numerics;
using System.Collections.Generic;

namespace ProjectWar.Fleet;

public enum OrderKind { Navigate, Hold, Focus, ClearFocus, Launch }
public enum Outcome { Fighting, Victory, Defeat, Draw }
public readonly record struct FleetOrder(int Fleet, OrderKind Kind, Vector2 Destination = default, int Target = -1);

// All mutable combat data is owned by a single fixed-step simulation.
// No Node, GodotObject, rendering callback, timer or system clock in this assembly.
public sealed partial class FleetBattle
{
    public const float Dt = 1f / 60;
    public const int WingCount = 8, FriendlyWings = 4;
    public static readonly Vector2 Bounds = new(4350, 3710);
    public readonly Design[] Designs;
    public readonly bool Endurance, SingleShip;
    public readonly int[] Flagships = new int[WingCount];
    public readonly int[] Reserve = new int[WingCount];
    public readonly int[] Focus = new int[WingCount];
    public readonly bool[] Launching = new bool[WingCount];
    private readonly int[] _capacity = new int[WingCount], _launchTick = new int[WingCount];
    internal struct Unit
    {
        public Vector2 Position, Velocity;
        public int Fleet, Squad, Design, FirstGun;
        public float Angle, Hp;
    }
    private struct Squad { public int Start, End, Enemy; }
    private struct Battery { public int Burst, Ammo, Barrel; public float Ready; }
    internal readonly Unit[] Units;
    private readonly Squad[] _squads;
    private readonly Battery[] _guns;
    private readonly Vector2?[] _destinations = new Vector2?[WingCount];
    private readonly Vector2[] _center = new Vector2[WingCount];
    private readonly int[] _alive = new int[WingCount];
    private readonly Vector2[] _steering;
    public int Tick { get; private set; }
    public int Fired { get; private set; }
    public int Hits { get; private set; }
    public int Lost { get; private set; }
    public int Peak { get; private set; }
    public int InFlight => _count;
    public int GunCount => _guns.Length;
    public Outcome Result { get; private set; }
    public int Alive(int fleet) => _alive[fleet];
    public Vector2 Center(int fleet) => _center[fleet];
    public Vector2? OrderAt(int fleet) => _destinations[fleet];
    private uint _seed = 0x5CA1AB1E;

    public FleetBattle(Design[] designs, int count, bool endurance = false, bool singleShip = false)
    {
        SingleShip = singleShip;
        if (singleShip) count = FriendlyWings * (2 + designs[0].Hangar + designs[1].Hangar);
        if (count < 40 || count > 1000) throw new ArgumentOutOfRangeException(nameof(count));
        Designs = designs;
        Array.Fill(Focus, -1);
        Array.Fill(Launching,true);
        Endurance = endurance;
        Units = new Unit[count];
        _steering = new Vector2[count];
        _next = new int[count];
        _rounds = new Projectile[count * 18];
        var guns = new List<Battery>();
        var squads = new List<Squad>();
        int cursor = 0;
        for (int f = 0; f < WingCount; f++)
        {
            int team = f / FriendlyWings, row = f % FriendlyWings;
            int total = team == 0 ? count * 2 / 5 : count - count * 2 / 5;
            int size = total / 4 + (row < total % 4 ? 1 : 0);
            int ships = Math.Max(1, (size + 3) / 7);
            Flagships[f] = cursor;
            if (singleShip)
            {
                ships = 1;
                _capacity[f] = Reserve[f] = designs[team].Hangar;
                size = 1 + Reserve[f];
                _launchTick[f] = 80 + row*38;
            }
            int fighters = Math.Max(2, (size * 3 + 7) / 14);
            int sign = team == 0 ? 1 : -1;
            float y = (row - 1.5f) * (singleShip ? 690 : 1580);
            for (int role = 0; role < 3; role++)
            {
                int n = role == 0 ? ships : role == 1 ? size - ships - fighters : fighters;
                int type = role * 2 + team;
                Design spec = designs[type];
                int cols = Math.Min(n, role == 0 ? 4 : 10);
                for (int j = 0; j < n; j++)
                {
                    if (j % 3 == 0)
                        squads.Add(new Squad { Start = cursor, End = cursor + Math.Min(n-j,3), Enemy = -1 });
                    int line = j / cols;
                    float forward = role switch { 0 => -1940 - 386 * line, 1 => -805 - 133 * line, _ => -550 - 105 * line };
                    float side = (j % cols - (Math.Min(n - line * cols, cols) - 1) * .5f) * (role == 0 ? 332 : 125);
                    var p = new Vector2(sign * (forward - (j%3) * 27), y + side);
                    if (singleShip) p = new Vector2(sign * (-1700 - 170 * (row % 2)), y);
                    Units[cursor++] = new Unit {
                        Fleet = f, Squad = squads.Count - 1, Design = type, FirstGun = guns.Count,
                        Position = p,
                        Angle = sign > 0 ? 0 : MathF.PI, Hp = singleShip && role != 0 ? 0 : spec.Health
                    };
                    foreach (var gun in spec.Guns)
                    {
                        float delay = role == 0 ? gun.Index * gun.Cooldown / gun.Count : 0;
                        guns.Add(new Battery { Ammo = gun.Magazine, Ready = delay + Next() * .65f });
                    }
                }
            }
        }
        _squads = squads.ToArray();
        _guns = guns.ToArray();
        if (singleShip)
        {
            _destinations[0] = Units[0].Position;
            Launching[0] = false;
            _launchTick[0] = 0;
        }
        IndexUnits();
    }

    private float Next()
    {
        _seed ^= _seed << 13; _seed ^= _seed >> 17; _seed ^= _seed << 5;
        return (_seed >> 8) * (1f / 16777216f);
    }
    public void GiveOrder(FleetOrder order)
    {
        if ((uint)order.Fleet >= WingCount) throw new ArgumentOutOfRangeException(nameof(order));
        int f = order.Fleet;
        ref readonly Unit ship = ref Units[Flagships[f]];
        if (!SingleShip || Result!=Outcome.Fighting || ship.Hp <= 0) return;
        switch (order.Kind)
        {
            case OrderKind.Navigate:
                if (float.IsFinite(order.Destination.X) && float.IsFinite(order.Destination.Y))
                    _destinations[f] = Vector2.Clamp(order.Destination, -Bounds, Bounds);
                break;
            case OrderKind.Hold:
                // Let the existing velocity decay instead of turning back to
                // the original order position as the hull coasts to a stop.
                _destinations[f] = Vector2.Clamp(ship.Position + ship.Velocity * (24*Dt), -Bounds, Bounds);
                break;
            case OrderKind.Focus:
                if ((uint)order.Target < Units.Length && Units[order.Target].Fleet/4 != f/4 && Units[order.Target].Hp > 0)
                    Focus[f] = order.Target;
                break;
            case OrderKind.ClearFocus: Focus[f] = -1; break;
            case OrderKind.Launch: Launching[f] = !Launching[f]; break;
        }
    }
    private static Vector2 Direction(float a) => new(MathF.Cos(a), MathF.Sin(a));
    private static Vector2 Rotate(Vector2 facing, Vector2 v) =>
        new(facing.X * v.X - facing.Y * v.Y, facing.Y * v.X + facing.X * v.Y);
    private static Vector2 Limit(Vector2 v) => v.LengthSquared() > 1 ? Vector2.Normalize(v) : v;
    private static float Face(float from, Vector2 delta, float max)
    {
        float turn = MathF.IEEERemainder(MathF.Atan2(delta.Y, delta.X) - from, MathF.Tau);
        return from + Math.Clamp(turn, -max, max);
    }

    public void Step()
    {
        if (Result != Outcome.Fighting) return;
        if (SingleShip)
        {
            LaunchWings();
            for (int f=0; f<WingCount; f++)
                if (Focus[f]>=0 && Units[Focus[f]].Hp<=0) Focus[f] = -1;
        }
        // Decisions are staggered. A group searches once for up to three members.
        for (int s = 0; s < _squads.Length; s++)
        {
            ref Squad squad = ref _squads[s];
            if (Tick > 0 && (Tick+s)%12 != 0 && squad.Enemy >= 0 && Units[squad.Enemy].Hp > 0) continue;
            int leader = squad.Start;
            while (leader < squad.End && Units[leader].Hp <= 0) leader++;
            if (leader < squad.End) squad.Enemy = Acquire(leader);
        }
        for (int i = 0; i < Units.Length; i++)
        {
            ref Unit u = ref Units[i];
            if (u.Hp <= 0) continue;
            var design = Designs[u.Design];
            int enemy = _squads[u.Squad].Enemy;
            Vector2 aim = enemy >= 0 ? Units[enemy].Position : u.Position + Direction(u.Angle);
            Vector2 delta = aim - u.Position;
            Vector2 steer;
            if (u.Design < 2 && _destinations[u.Fleet] is Vector2 goal)
            {
                // A captain sets a course. Traverse and weapon selection are independent.
                Vector2 course = goal - u.Position;
                if (course.LengthSquared() > 64) u.Angle = Face(u.Angle, course, design.Turn * Dt);
                var heading = Direction(u.Angle);
                float speed = course.LengthSquared() <= 64 ? 0 :
                    MathF.Min(1,course.Length()/150) * MathF.Max(0, Vector2.Dot(heading,Vector2.Normalize(course)));
                _steering[i] = heading * (speed * design.Speed) + Separation(i)*design.Speed*.3f;
                continue;
            }
            else if (enemy >= 0)
            {
                float distance = MathF.Max(1, delta.Length());
                Vector2 dir = delta / distance;
                float reach = u.Design < 2 ? 2930 : u.Design < 4 ? 940 : 625;
                float side = u.Design < 2 ? .04f : u.Design < 4 ? .34f : .72f;
                steer = dir * Math.Clamp((distance - reach - 50 * (i%5)) / 370, -.65f, 1)
                      + new Vector2(-dir.Y, dir.X) * (i%2 == 0 ? side : -side);
            }
            else steer = default;
            _steering[i] = Limit(steer + Separation(i)) * design.Speed;
            if (enemy >= 0) u.Angle = Face(u.Angle, delta, design.Turn * Dt);
        }
        // Commit movement together so steering always sees the previous complete state.
        for (int i = 0; i < Units.Length; i++)
        {
            ref Unit u = ref Units[i];
            if (u.Hp <= 0) continue;
            u.Velocity += (_steering[i] - u.Velocity) * (u.Design < 2 ? .04f : .15f);
            u.Position = Vector2.Clamp(u.Position + u.Velocity * Dt, -Bounds, Bounds);
        }
        IndexUnits();
        for (int i = 0; i < Units.Length; i++)
        {
            ref Unit u = ref Units[i];
            if (u.Hp <= 0) continue;
            int target = _squads[u.Squad].Enemy;
            if (target >= 0) Fire(ref u, target);
        }
        Fly();
        Tick++;
        if (SingleShip)
        {
            bool friends = false, foes = false;
            for (int f=0; f<FriendlyWings; f++)
            {
                friends |= Units[Flagships[f]].Hp > 0;
                foes |= Units[Flagships[f+FriendlyWings]].Hp > 0;
            }
            if (!friends || !foes) Result = friends ? Outcome.Victory : foes ? Outcome.Defeat : Outcome.Draw;
        }
    }

    private void LaunchWings()
    {
        for (int f=0; f<WingCount; f++)
        {
            if (Reserve[f]==0 || Tick < _launchTick[f]) continue;
            int ship = Flagships[f];
            if (Units[ship].Hp <= 0 || !Launching[f]) continue;
            int n = _capacity[f]-Reserve[f];
            ref Unit next = ref Units[ship+1+n];
            next.Hp = Designs[next.Design].Health;
            next.Angle = Units[ship].Angle;
            next.Position = Units[ship].Position + Rotate(Direction(next.Angle),new Vector2(196,n%2==0 ? -53 : 53));
            next.Velocity = Direction(next.Angle) * Designs[next.Design].Speed;
            Reserve[f]--;
            _launchTick[f] = Tick+36;
        }
    }

    private void Fire(ref Unit u, int nearest)
    {
        var mounts = Designs[u.Design].Guns;
        var facing = Direction(u.Angle);
        float now = Tick * Dt;
        for (int j = 0; j < mounts.Length; j++)
        {
            ref Battery gun = ref _guns[u.FirstGun + j];
            if (now + .00001f < gun.Ready) continue;
            var m = mounts[j];
            var pivot = u.Position + Rotate(facing, m.Pivot);
            int priority = u.Design < 2 ? Focus[u.Fleet] : -1;
            int target = priority >= 0 && Vector2.DistanceSquared(Units[priority].Position,pivot) <= m.Range*m.Range
                ? priority : nearest;
            var delta = Units[target].Position - pivot;
            var velocity = Units[target].Velocity;
            if (delta.LengthSquared() > m.Range * m.Range) continue;
            if (delta.LengthSquared() < 1) continue;
            Vector2 lead = delta + velocity * (delta.Length() / m.Speed);
            var axis = lead.LengthSquared() > 1 ? Vector2.Normalize(lead) : facing;
            if (u.Design >= 2 && Vector2.Dot(axis, facing) < .92f) continue;
            do
            {
                Vector2 offset = m.Muzzle;
                offset.Y += (gun.Barrel++ & 1) * m.Alternate;
                Vector2 origin = pivot + Rotate(axis,offset);
                Vector2 ray = Rotate(axis, Direction((Next() - .5f) * m.Spread));
                Launch(origin, ray, m, u.Fleet / 4);
                bool empty = m.Magazine > 0 && --gun.Ammo == 0;
                int previous = gun.Burst++;
                if (gun.Burst == m.Times.Length || empty)
                {
                    gun.Burst = 0;
                    gun.Ready = now + (empty ? m.Reload : m.Cooldown);
                    if (empty) gun.Ammo = m.Magazine;
                    break;
                }
                gun.Ready = now + m.Times[gun.Burst] - m.Times[previous];
                // Identical salvo timestamps denote simultaneous barrels.
            } while (gun.Ready <= now + .00001f);
        }
    }
}
