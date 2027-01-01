extends RefCounted
## Assign a destination inside the objective, without changing which objective
## was chosen. Only the authority needs to remember the approach positions.
const SPACING := 94.0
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
	return ai._drive.recall(ai.world, ai, actor.state_kernel, state, base, target, ai.world.elapsed)

static func avoid_neighbors(ai, actor: WarCombatActor, move: Vector2, staging: bool) -> Vector2:
	var steer: Vector3 = ai._drive.neighbors(actor.state_kernel,ai.world.spatial.native_grid,
			move,staging,actor.motor.speeds[6],SPACING)
	if steer.z != 0: ai.memory[actor.actor_id].braking = true
	return Vector2(steer.x,steer.y)
