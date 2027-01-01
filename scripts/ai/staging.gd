extends RefCounted
## Assign a destination inside the objective, without changing which objective
## was chosen. Only the authority needs to remember the approach positions.
const Navigation = preload("res://scripts/ai/navigation.gd")
const SPACING := 94.0
const RECALL_TRAVEL_TIME := 13.0
const SAFE_SECONDS := 4.0
const DISENGAGE_DISTANCE := 300.0
const DANGER_RADIUS := 1600.0
const CLOSE_THREAT := 550.0

static func station(ai, actor: WarCombatActor, state: Dictionary, site: Dictionary, supply: bool) -> Vector2:
	var now: float = ai.world.elapsed
	if state.get("station_id") == site.id and state.get("station_until",0.0) > now:
		state.station_until = now + 1.0
		return state.station
	var center := Vector2(site.x,site.y)
	var radius: float = ai.world.base_radius(site) if supply else site.radius
	# The first new assignment of a decision round snapshots live claims.
	# Subsequent assignments update this snapshot in actor order. Manual
	# decisions outside the roster sample live AI memory on every call.
	var grid = ai.world.spatial.native_grid
	var codes: Dictionary = ai.station_codes
	if codes.is_empty() or ai.world.spatial.decisions == null:
		codes.clear()
		var tags := PackedInt32Array()
		var positions := PackedVector2Array()
		tags.resize(ai.world.actors.size())
		positions.resize(tags.size())
		for id in ai.memory:
			var reserved: Dictionary = ai.memory[id]
			if not reserved.has("station_id") or reserved.get("station_until",0.0) <= now: continue
			if id < 0 or id >= tags.size(): continue
			tags[id] = codes.get_or_add(reserved.station_id,codes.size()+1)
			positions[id] = reserved.station
		grid.seed_stations(tags,positions)
	var code: int = codes.get_or_add(site.id,codes.size()+1)
	# Reuse the radial offsets, never the result of obstacle or occupancy
	# tests: construction, demolition and other waves change those live.
	var distance := radius * (0.8 if supply else 0.69)
	var ring: PackedVector2Array = ai.station_rings.get(distance,PackedVector2Array())
	if ring.is_empty():
		var count := clampi(floori(TAU * distance / SPACING),6,32)
		for i in count: ring.append(Vector2.from_angle(TAU*i/count)*distance)
		if ai.station_rings.size() < 64: ai.station_rings[distance] = ring
	var city = ai.world.city
	var candidates := PackedVector2Array()
	for i in range(ring.size() if supply else ring.size()+1):
		var pos := center if i == ring.size() else center + ring[i]
		if not city.grid.is_point_solid(city.cell_for(pos)): candidates.append(pos)
	var best: Vector2 = grid.choose_station(actor.state_kernel,code,center,radius,SPACING,candidates)
	state.station_id = site.id
	state.station = best
	state.station_until = now + 1.0
	actor.path.clear()
	actor.path_refresh = 0
	return best

# Remember the last exposed position, not just the current target. Breaking
# line of sight or losing target selection alone must not start a recall.
static func exposed(actor: WarCombatActor, state: Dictionary, now: float) -> void:
	state.last_exposure = actor.position
	state.retry_return = now + SAFE_SECONDS

static func unsafe(ai, actor: WarCombatActor, target) -> bool:
	var world=ai.world
	if actor.burn_remaining>0 or ai.Threats.avoid_projectiles(ai,actor,true)!=Vector2.ZERO:return true
	for base in Session.city.bases:
		if int(base.owner)!=actor.team and actor.position.distance_squared_to(Vector2(base.x,base.y))<DANGER_RADIUS*DANGER_RADIUS and world.city.base_alive(base):return true
	# Include pursuers outside the forward engagement area and unselected
	# enemies. A single corner is not reliable cover at close range.
	if world.spatial.native_grid.recall_threat(world,actor.position,actor.team,DANGER_RADIUS,CLOSE_THREAT):return true
	return is_instance_valid(target) and target.hp>0 and not target.awaiting_deployment and ai.in_sight(actor,target) and world.line_clear(actor.position,target.position)

static func return_if_safe(ai, actor: WarCombatActor, state: Dictionary, base: Dictionary, target) -> bool:
	var world = ai.world
	if world.operation != null or actor.cargo != null or not actor.can_emergency_return(): return false
	var distance := actor.position.distance_to(Vector2(base.x,base.y)) - float(world.base_radius(base))
	var speed := maxf(actor.motor.speeds[0],(actor.motor.speeds[0]+actor.motor.speeds[6])*0.5)
	if actor.in_space: speed *= 1.25
	if distance < maxf(2000.0, speed * RECALL_TRAVEL_TIME): return false
	if unsafe(ai,actor,target):
		exposed(actor,state,world.elapsed)
		return false
	if world.elapsed < float(state.get("retry_return",0.0)): return false
	if state.has("last_exposure") and actor.position.distance_squared_to(state.last_exposure)<DISENGAGE_DISTANCE*DISENGAGE_DISTANCE:return false
	state.next_safety_check = world.elapsed + 0.2
	state.retry_return = world.elapsed + 5.0
	state.boost = false
	state.erase("boost_direction")
	actor.path.clear()
	actor.path_refresh = 0
	world.submit_ai_command(actor.actor_id,{"return_destination":str(base.id)})
	return true

static func approach(world, actor: WarCombatActor, state: Dictionary, destination: Vector2) -> Vector2:
	var offset := destination - actor.position
	if offset.length_squared() > 230*230:
		# On open ground follow the individual approach lane, not a shared
		# diagonal grid waypoint. Keep normal pathfinding near obstacles/cliffs.
		if not actor.in_space and actor.relief == null and offset.length_squared() < 1800*1800:
			var side := offset.normalized().orthogonal() * WarCombatActor.RADIUS
			if world.line_clear(actor.position,destination) and world.line_clear(actor.position+side,destination+side) and world.line_clear(actor.position-side,destination-side):
				actor.path.clear()
				state.braking = offset.length() < 230 + actor.velocity.length() * 0.5
				return offset.normalized()
		return Navigation.follow(world,actor,state,destination)
	if not world.line_clear(actor.position,destination):
		return Navigation.follow(world,actor,state,destination)
	# The A* waypoint tolerance is almost one body wide. Finish with precise
	# steering so two adjacent slots don't collapse onto the same grid cell.
	state.braking = true
	actor.path.clear()
	var coast := Navigation.space_drag(actor) if actor.in_space else (0.64 if actor.motor.hover else 0.32)
	var correction := offset - actor.velocity * coast
	if offset.length_squared() < 18*18 or correction.length_squared() < 12*12: return Vector2.ZERO
	if not actor.motor.vehicle.is_empty() and correction.dot(offset) <= 0: return Vector2.ZERO
	return (correction / maxf(55,actor.motor.speeds[0]*coast)).limit_length()

static func avoid_neighbors(ai, actor: WarCombatActor, move: Vector2, staging: bool) -> Vector2:
	var steer: Vector3 = ai._drive.neighbors(actor.state_kernel,ai.world.spatial.native_grid,
			move,staging,actor.motor.speeds[6],SPACING)
	if steer.z != 0: ai.memory[actor.actor_id].braking = true
	return Vector2(steer.x,steer.y)
