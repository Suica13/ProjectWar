extends RefCounted

const Plans := preload("res://scripts/maps/field_structures.gd")
const Perception := preload("res://scripts/ai/perception.gd")

static func clear_corridor(ai, origin: Vector2, point: Vector2) -> bool:
	var shots = ai.world.projectile_system
	return shots.probe_sight and shots.native_query.clear_corridor(origin,point)

static func obstacle(ai, actor: WarCombatActor, point: Vector2, probe := true) -> Dictionary:
	var shots = ai.world.projectile_system
	return Perception.director.obstacle(shots, shots.native_query if probe and shots.probe_sight else null,
		actor.state_kernel, point)

# Pass scene-owned references for this query only. The director retains
# neither physics results nor building dictionaries between decisions.
static func engage(ai,actor:WarCombatActor,state:Dictionary,plan:Dictionary,destination:Vector2,hq:bool,blocker:Dictionary={},steering:=Vector2.ZERO) -> void:
	var world = ai.world
	var city = world.city
	if not hq and blocker.is_empty() and city.tower_sites.is_empty() and world.engineering.all_sites.is_empty():
		state.erase("structure_id")
		return
	var shots = world.projectile_system
	Perception.director.engage(actor.state_kernel, world.spatial.native_grid, state, plan, destination,
		hq, blocker, steering, shots, shots.native_query if shots.probe_sight else null, city.buildings,
		city.tower_sites, world.engineering.all_sites, Plans.TOWERS, actor.turret_angles, actor.relief,
		Vector2(Session.city.width,Session.city.height), actor.arsenal.sensor_reach, world.elapsed)

static func apply(ai,actor:WarCombatActor,plan:Dictionary,point:Vector2,blocking_hit:Dictionary={}) -> void:
	Perception.director.attack(actor.state_kernel, ai.world.spatial.native_grid, plan, point,
		blocking_hit, ai.world.city.buildings, Plans.TOWERS, actor.turret_angles, actor.relief,
		Vector2(Session.city.width,Session.city.height))
