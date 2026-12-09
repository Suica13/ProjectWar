# Runtime AI modules

`BattleAI` schedules decisions and produces the same combat commands used by players. It does not branch on contract mode. Contract mission objectives and spawn layouts remain in `expedition_rules.gd`; its patrol, pursuit and reinforcement-wave behavior has been removed. The contract entrance remains locked.

## Responsibilities

| Module | Responsibility |
| --- | --- |
| `formation.gd` | Faction, terrain and COST-compatible formations; cached candidate lists |
| `objectives.gd` | Enemy HQ and capture-point selection |
| `orders.gd` | Authority-owned producer intents, priority, expiry and patrol waypoints |
| `perception.gd` | Spatial target queries, reaction delay and weapon-aware sensor range |
| `navigation.gd` | Budgeted routes, unchanged-route reuse and stuck recovery |
| `threats.gd` | Shared projectile threat index and avoidance |
| `combat.gd` | Weapon readiness, selection, aiming, spacing, charging and artillery requests |
| `structure_combat.gd` | Shared weapon rules applied to stationary HQ objectives |
| `special_tactics.gd` | Ballistic aircraft bombing and melee counters |

Policies use runtime weapon capabilities, rather than lists of special unit IDs. Snipers hold their effective range and use scope; close threats cause retreat or selection of another usable weapon. Mortars enforce minimum range, ground targets and a friendly-unit safety radius covering blast and scatter. They submit `artillery_slot` through the actual arsenal channel, so channeling, shell schedules, ammunition and cooldown remain authoritative. Aircraft aim their ballistic landing point and continue flying through release.

## Commander and map-script integration

These are integration hooks, not a commander UI or a map scripting language:

```gdscript
world.ai.issue_order(actor_id, "commander", {
    "kind": "hold",
    "position": rally_point,
    "radius": 350,
    "priority": 10,
    "ttl": 30
})
world.ai.issue_order(actor_id, "map_script", {
    "kind": "patrol",
    "waypoints": [point_a, point_b],
    "priority": 20,
    "ttl": 60
})
world.ai.clear_order(actor_id, "map_script")
```

Supported kinds are `move`, `hold`, `patrol` and `attack`. An attack order uses `target` as an actor ID and follows its current location. An unavailable target falls back to ordinary objectives. A move or patrol order controls routing while allowing opportunistic fire. Hold orders constrain pursuit to the specified radius. Emergency retreat and projectile avoidance can override movement for survival.

Each producer owns one replaceable entry per actor. Higher priority wins; the newest serial breaks ties. Expiry uses authoritative match time, so pausing does not consume the TTL. Omitting TTL retains an order until replaced or cleared. Clearing a higher-priority producer exposes the lower-priority order again. Limits are four producers per actor, 32 patrol points, priority -100 through 100, and hold radius 80 through 5000 world units. Invalid or nonfinite positions are rejected.

Only the authority may issue or clear orders. Human-owned actors cannot receive AI orders. Order data contains no scene-object references and travels in authority recovery snapshots. Intent persists across an AI's redeployment; tactical memory and navigation state restart. Patrol progress restarts after authority migration. Future external command endpoints must authenticate the producer before calling these internal hooks.

## Budgets and validation

Decision intervals remain personality-based (0.18/0.22/0.32 seconds), under the existing world decision budget. Projectile indexing refreshes at most 10 times per simulated second. Perception reuses spatial-query buffers; long-range weapons have a 3600-unit sensor cap. Navigation retains the world path budget and avoids rebuilding unchanged routes.

Run `tests/ai_modular_revision.gd` for real mortar emission, sniper range/scope, turret bearing, secondary charge, bombing, counters, order precedence/expiry/patrol and authority recovery. Existing AI, artillery, launcher and network tests remain relevant. These tests do not prove optimal tactics for every unfinished imported unit.
