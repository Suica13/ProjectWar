extends RefCounted
# Resolve only for a local scene. The relay can still preload scripts.
static var director: RefCounted:
	get:
		if director == null: director = preload("res://scripts/core/battle_backend.gd").required("WarAiDirector")
		return director

static func perception_radius(actor: WarCombatActor) -> float:
	return director.radius(actor.arsenal.sensor_reach)

static func in_sight(actor: WarCombatActor, target: WarCombatActor) -> bool:
	return in_range(actor,target,perception_radius(actor)) and actor.UnitEnvironment.can_shoot(actor,target)

static func in_range(actor: WarCombatActor, target: WarCombatActor, radius: float, fraction := 1.0) -> bool:
	return director.in_range(actor.position, target.position, radius, fraction)

static func needs_search(state: Dictionary, now: float) -> bool:
	return director.needs_search(state, now)

static func choose(ai, actor: WarCombatActor, state: Dictionary, personality: int):
	var world = ai.world
	return director.acquire(actor.state_kernel, state, world.elapsed, personality, world.spatial.native_grid,
		ai.target_pressure, actor.arsenal.sensor_reach, actor.relief, world.actors)
