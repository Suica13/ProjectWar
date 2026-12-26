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
	var center := Vector2(site.x,site.y)
	var radius: float = ai.world.base_radius(site) if supply else site.radius
	if state.get("station_id") == site.id and state.get("station_until",0.0) > now:
		state.station_until = now + 1.0
		return state.station
	# Count both actors already standing here (including humans) and inbound
	# AI. An expired reservation never blocks a later wave or a different order.
	var taken := PackedVector2Array()
	for other in ai.world.actors:
		if other == actor or other.team != actor.team or other.hp <= 0 or other.awaiting_deployment: continue
		var reserved: Dictionary = ai.memory.get(other.actor_id,{})
		if reserved.get("station_id") == site.id and reserved.get("station_until",0.0) > now:
			taken.append(reserved.station)
		elif center.distance_squared_to(other.position) < radius*radius:
			taken.append(other.position)
	var distance := radius * (0.8 if supply else 0.69)
	var count := clampi(floori(TAU * distance / SPACING),6,32)
	var best := center
	var best_score := INF
	var city = ai.world.city
	for i in range(count if supply else count+1):
		var pos := center if i == count else center + Vector2.from_angle(TAU*i/count)*distance
		if city.grid.is_point_solid(city.cell_for(pos)): continue
		var score := pos.distance_to(actor.position)
		for busy in taken:
			score += maxf(0,SPACING-pos.distance_to(busy))*30.0
		if score < best_score:
			best_score = score
			best = pos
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
	world.spatial.query_into(ai.nearby_actors,actor.position,DANGER_RADIUS)
	for other in ai.nearby_actors:
		if other.team==actor.team or other.awaiting_deployment or other.hp<=0 or other.parked_by>=0:continue
		if actor.position.distance_squared_to(other.position)<CLOSE_THREAT*CLOSE_THREAT or world.line_clear(actor.position,other.position):return true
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
	var separation := Vector2.ZERO
	ai.world.spatial.query_into(ai.nearby_actors,actor.position,240 if staging else 110)
	for other in ai.nearby_actors:
		if other == actor or other.awaiting_deployment: continue
		var away: Vector2 = actor.position - other.position
		var gap := away.length()
		var friendly: bool = staging and other.team == actor.team
		var spacing := SPACING if friendly else 110.0
		if gap < spacing:
			var outward := away/gap if gap > 1 else (Vector2.RIGHT if actor.actor_id < other.actor_id else Vector2.LEFT)
			separation += outward * (1.0-gap/spacing) * (2.5 if friendly else 1.2)
		if not friendly or move.is_zero_approx(): continue
		# Predict a crossing before applying the large boost-start impulse.
		var intended := move * maxf(actor.velocity.length(),actor.motor.speeds[6])
		var closing: Vector2 = intended.lerp(actor.velocity,0.4) - other.velocity
		if closing.dot(away) < 0:
			var t := clampf(-away.dot(closing)/maxf(1,closing.length_squared()),0,0.58)
			var miss := away + closing*t
			if miss.length_squared() < SPACING*SPACING:
				ai.memory[actor.actor_id].braking = true
				var weight := 1.0-miss.length()/SPACING
				separation += away.normalized()*weight
				if miss.length_squared() > 16: separation += miss.normalized()*weight
		if move.dot(away) < 0:
			# Pass on the right when closing head-on. For queues, yield to the
			# unit ahead and pass on the side already closest to this lane.
			var forward := move.normalized()
			var lateral := forward.orthogonal()
			var side := away.dot(lateral)
			if absf(side) < 70.0:
				var weight := clampf((160.0-gap)/85.0,0,1)*(1.0-absf(side)/70.0)
				var pass_sign := 1.0 if absf(side)<8 or other.velocity.dot(forward)<-20 else signf(side)
				separation += (lateral*pass_sign - forward*0.75)*weight
	return (move+separation).limit_length()
