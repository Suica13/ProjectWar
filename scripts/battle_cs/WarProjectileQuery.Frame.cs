using Godot;
using System;

namespace ProjectWar.Battle;

public partial class WarProjectileQuery
{
    // All arrays reachable from the worker contain values only. The managed
    // owner's parallel table, sprite rigs, physics queries, and presentation
    // queues belong exclusively to the main-thread adapter.
    private readonly record struct Hull(Vector2 Position, double RadiusSquared, int Team, bool Shield, bool Dead);
    private readonly record struct Candidate(int Index, double Distance, bool Possible);
    private struct Plan
    {
        internal long Generation, Revision;
        internal int First, Count, Team;
        internal bool Blocked, Expires;
        internal Vector2 End;
        internal double Travel, Age, Life, Remaining, Trail, Elevation;
    }

    private sealed partial class FlightFrame
    {
        internal int[] Heads = [], Links = [], Order = [];
        internal int Columns, Rows, Living, Ordered;
        internal double CellSize, Delta;
        internal bool Visual;
        internal BattleSurface? Surface;
        internal Round[] Live = [];
        internal Hull[] Hulls = [];
        internal Plan[] Plans = [];
        internal Candidate[] Candidates = [];
        internal long Revision;
        private int _end, _saved;
        private byte[] _walls = [];
        private int _wallColumns, _wallRows;
        private double _wallCell;
        private FriendlyCell[] _friendly = [];

        internal void Run()
        {
            if (Plans.Length < Ordered) Array.Resize(ref Plans, Math.Max(32, Ordered * 2));
            _end = 0;
            for (int i = Ordered - 1; i >= 0; --i)
            {
                int row = Order[i];
                if (row < 0 || !Live[row].Active) { Plans[i] = default; continue; }
                ref readonly var r = ref Live[row];
                Plans[i] = Predict(in r, Delta, Visual || r.Ghost);
            }
            for (int i = 0; i < Size; ++i)
            {
                int index = Slots[i];
                MovePath(index);
            }
            _saved = _end;
            Size = 0;
        }

        // A scene event can alter a later shot, even though geometry for
        // the whole tick is ready. Retry into the scratch tail, never over
        // another round's slice. The same solver serves isolated probes.
        internal void Scratch() => _end = _saved;
        internal Plan Predict(in Round r, double delta, bool clear)
        {
            Plan plan = new() { Generation = r.Generation, Team = r.Team, Revision = Revision, Blocked = true };
            if (r.Life <= 0 || r.Speed <= 0 || r.Remaining <= 0) return plan;
            plan.Travel = Math.Min(r.Speed * delta, r.Remaining);
            plan.Expires = r.Life <= delta || plan.Travel >= r.Remaining;
            if (plan.Travel <= 0 || (plan.Expires && !r.Plain)) return plan;
            plan.End = r.Start + r.Direction * (float)plan.Travel;
            plan.Blocked = false;
            // Include hull candidates even when the wall mask is conservative.
            // This lets an exact miss continue in place without a second sweep.
            if (!clear) Trace(ref plan, r.Start, r.Direction, true);
            plan.Age = r.Age + delta;
            plan.Life = r.Life - delta;
            plan.Remaining = r.Remaining - plan.Travel;
            plan.Trail = r.Trail + delta;
            plan.Elevation = Altitude(plan.End, r.Elevation, r.Initial, r.Descent, plan.Age, delta, r.Space);
            return plan;
        }

        internal double Height(Vector2 point)
        {
            if (Surface == null) return 1;
            if (Surface.HasRelief) return Math.Min(0, Surface.Ground(point)) + 1;
            return Surface.WaterAt(point) ? 1 + Surface.Shallow : 1;
        }

        internal double Altitude(Vector2 point, double elevation, double initial, double descent,
            double age, double delta, bool space)
        {
            if (space) return elevation;
            if (initial > 1 && age < descent) return Mathf.Lerp(initial, 1.0, age / descent);
            if (elevation == 1 && (Surface == null || (!Surface.HasRelief && !Surface.HasWater))) return 1;
            return Mathf.MoveToward(Math.Min(1, elevation), Height(point), delta * 160.0);
        }

        internal void Trace(ref Plan plan, Vector2 from, Vector2 direction, bool scene = false, double radiusScale = 1)
        {
            plan.Blocked = Rows == 0 || CellSize <= 0 || MayCrossWall(from, plan.End);
            if (plan.Blocked && !scene) return;
            Vector2 center = (from + plan.End) * 0.5f;
            double radius = plan.Travel * 0.5 + 80;
            var ray = new Sweep(from, direction, center, radius * radius, plan.Travel, plan.Team, radiusScale * radiusScale);
            plan.First = _end;
            Walk(ref ray, center, radius, true, plan.Team);
            plan.Count = _end - plan.First;
        }

        internal interface IVisitor { void Visit(int index, FlightFrame frame); }
        private readonly struct Sweep(Vector2 origin, Vector2 direction, Vector2 midpoint, double squared, double range, int team, double scale) : IVisitor
        {
            public void Visit(int index, FlightFrame frame)
            {
                ref readonly Hull hull = ref frame.Hulls[index];
                if (hull.Team == team || midpoint.DistanceSquaredTo(hull.Position) > squared) return;
                bool possible = Chord(origin - hull.Position, direction, range, hull.RadiusSquared * scale, out double distance);
                // An extended shield can intersect even where the hull misses.
                if (!possible && !hull.Shield) return;
                if (frame._end == frame.Candidates.Length)
                    Array.Resize(ref frame.Candidates, Math.Max(64, frame._end * 2));
                frame.Candidates[frame._end++] = new Candidate(index, distance, possible);
            }
        }

        // Conservative epsilon is only for broad-phase inclusion. Actual
        // contact uses the original float dots and exact double chord.
        internal static bool Chord(Vector2 offset, Vector2 direction, double range,
            double radiusSquared, out double distance)
        {
            distance = double.PositiveInfinity;
            double b = offset.Dot(direction), squared = offset.LengthSquared();
            double discriminant = b * b - squared + radiusSquared;
            if (discriminant < 0) return discriminant >= -0.01;
            double chord = Math.Sqrt(discriminant);
            double entry = Math.Max(0, -b - chord);
            bool inside = squared <= radiusSquared;
            if (entry <= range && (inside || -b + chord >= 0)) distance = entry;
            return -b - chord <= range + 0.0001 && (inside || -b + chord >= -0.0001);
        }

        internal void Walk<T>(ref T search, Vector2 point, double radius, bool attack, int team) where T : struct, IVisitor
        {
            if (Rows == 0 || CellSize <= 0) return;
            int x0 = Cell(point.X - radius, CellSize, Columns), x1 = Cell(point.X + radius, CellSize, Columns);
            int y0 = Cell(point.Y - radius, CellSize, Rows), y1 = Cell(point.Y + radius, CellSize, Rows);
            if ((x1 - x0 + 1) * (y1 - y0 + 1) > Living)
            {
                for (int i = 0; i < Hulls.Length; ++i) search.Visit(i, this);
                return;
            }
            if (_friendly.Length < Heads.Length) Array.Resize(ref _friendly, Heads.Length);
            for (int x = x0; x <= x1; ++x)
            for (int y = y0; y <= y1; ++y)
            {
                int cell = y * Columns + x, i = Heads[cell];
                if (i < 0) continue;
                ref FriendlyCell bucket = ref _friendly[cell];
                bool classify = attack && Hulls.Length >= 96 && bucket.Generation != Revision;
                if (attack && bucket.Generation == Revision && bucket.Team == team) continue;
                for (int left = Links.Length; left > 0 && (uint)i < Links.Length; --left)
                {
                    search.Visit(i, this);
                    if (classify) classify = Hulls[i].Team == team;
                    i = Links[i];
                }
                if (classify && i < 0) bucket = new FriendlyCell { Generation = Revision, Team = team };
            }
        }

        // Coarse occupancy is conservative. On demolition an occupied cell can
        // still cover a second wall, so only the exact physics test drops it.
        internal void set_terrain(byte[] mask, int width, double scale)
        {
            ++Revision;
            _walls = mask;
            _wallColumns = width;
            _wallRows = width > 0 && mask.Length % width == 0 ? mask.Length / width : 0;
            _wallCell = scale;
        }

        internal bool mark_obstacle(Rect2I cells)
        {
            if (cells.Position.X < 0 || cells.Position.Y < 0 || !cells.HasArea() ||
                cells.End.X > _wallColumns || cells.End.Y > _wallRows) return false;
            ++Revision;
            for (int y = cells.Position.Y; y < cells.End.Y; ++y)
                Array.Fill(_walls, (byte)1, y * _wallColumns + cells.Position.X, cells.Size.X);
            return true;
        }

        // Certify clear sight only. A marked cell may contain a tiny polygon, a
        // demolished building or a friendly wall, all of which require the normal
        // physics query. The level's one-pixel conservative border covers edges.
        internal bool clear_corridor(Vector2 from, Vector2 to)
        {
            if (_wallRows == 0 || _wallCell <= 0 || !from.IsFinite() || !to.IsFinite() ||
                from.X < 0 || to.X < 0 || from.Y < 0 || to.Y < 0 ||
                Math.Max(from.X, to.X) >= _wallColumns * _wallCell ||
                Math.Max(from.Y, to.Y) >= _wallRows * _wallCell) return false;
            int x = (int)(from.X / _wallCell), y = (int)(from.Y / _wallCell);
            int targetX = (int)(to.X / _wallCell), targetY = (int)(to.Y / _wallCell);
            int stepX = Math.Sign(targetX - x), stepY = Math.Sign(targetY - y);
            double dx = Math.Abs((double)to.X - from.X), dy = Math.Abs((double)to.Y - from.Y);
            // Compare crossing times by cross multiplication. Integer cells are
            // visited in increasing ray order, including both sides of a corner.
            double nextX = Math.Abs((stepX > 0 ? x + 1 : x) * _wallCell - from.X) * dy;
            double nextY = Math.Abs((stepY > 0 ? y + 1 : y) * _wallCell - from.Y) * dx;
            while (true)
            {
                if (_walls[y * _wallColumns + x] != 0) return false;
                if (x == targetX && y == targetY) return true;
                if (x != targetX && (y == targetY || nextX <= nextY))
                {
                    if (nextX == nextY && y != targetY && _walls[(y + stepY) * _wallColumns + x] != 0) return false;
                    x += stepX;
                    nextX += _wallCell * dy;
                }
                else
                {
                    y += stepY;
                    nextY += _wallCell * dx;
                }
            }
        }

        internal bool MayCrossWall(Vector2 from, Vector2 to)
        {
            if (_wallRows == 0 || _wallCell <= 0 || !from.IsFinite() || !to.IsFinite()) return true;
            int x0 = Cell(Math.Min(from.X, to.X), _wallCell, _wallColumns);
            int x1 = Cell(Math.Max(from.X, to.X), _wallCell, _wallColumns);
            int y0 = Cell(Math.Min(from.Y, to.Y), _wallCell, _wallRows);
            int y1 = Cell(Math.Max(from.Y, to.Y), _wallCell, _wallRows);
            if ((x1 - x0 + 1) * (y1 - y0 + 1) > 32) return !clear_corridor(from, to);
            for (int y = y0; y <= y1; y++)
            for (int x = x0; x <= x1; x++)
                if (_walls[y * _wallColumns + x] != 0) return true;
            return false;
        }

    }
}
