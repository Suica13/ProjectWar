using Godot;
using GArray = Godot.Collections.Array;

namespace ProjectWar.Battle;

public partial class WarMotorKernel
{
    internal bool TrackAudio { get; private set; }
}

public partial class WarUnitState
{
    // A mounted pilot makes no movement loop. A boosted tank uses the
    // propulsion voice even when normal track movement would be suppressed.
    internal bool HasMovementLoop()
    {
        if (hp <= 0 || stun_remaining > 0 || mount_info.Count != 0) return false;
        if (evasion > 0 || boosting) return true;
        bool movingSound = _motor.TrackAudio
            ? !in_space && elevation <= 1.1 && !awaiting_deployment
            : _motor.Hover;
        return movingSound && Body.Velocity.LengthSquared() > 25;
    }
}

public partial class WarBattleGrid
{
    private int[] _voiceOrder = [];
    private float[] _voiceDistance = [];

    // Live seat order is the tie-breaker. A spatial cell walk would reorder
    // ties and exclude e.g. an evading unit outside the last grid snapshot.
    // Standalone audio previews pass arbitrary subsets, never bind a roster
    // here: doing so would detach the actors from their simulation columns.
    public void select_engines(GArray actors, Vector2 listener, int capacity, GArray result)
    {
        result.Clear();
        if (capacity <= 0) return;
        if (_voiceOrder.Length < capacity)
        {
            _voiceOrder = new int[capacity];
            _voiceDistance = new float[capacity];
        }

        int length = actors.Count;
        bool bound = Seats.Length == length;
        int count = 0;
        for (int i = 0; i < length; ++i)
        {
            var seat = bound ? Seats[i] : actors[i].AsGodotObject().Get(State).As<WarUnitState>();
            if (!seat.HasMovementLoop()) continue;
            float distance = seat.Body.Position.DistanceSquaredTo(listener);
            if (distance >= 1440000f || (count == capacity && distance >= _voiceDistance[count - 1]))
                continue;
            int at = count;
            while (at > 0 && distance < _voiceDistance[at - 1]) --at;
            if (at >= capacity) continue;
            if (count < capacity) ++count;
            for (int j = count - 1; j > at; --j)
            {
                _voiceDistance[j] = _voiceDistance[j - 1];
                _voiceOrder[j] = _voiceOrder[j - 1];
            }
            _voiceDistance[at] = distance;
            _voiceOrder[at] = i;
        }
        for (int i = 0; i < count; ++i)
            result.Add(actors[_voiceOrder[i]]);
    }
}
