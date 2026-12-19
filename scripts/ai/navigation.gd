extends RefCounted
static func follow(world, actor: WarCombatActor, state: Dictionary, destination: Vector2) -> Vector2:
	if actor.in_space and world.line_clear(actor.position, destination):
		actor.path.clear()
		return space_approach(actor, state, destination)
	var move := Vector2.ZERO
	if actor.path_refresh <= 0:
		# A route to an unchanged objective remains valid while the unit advances.
		# Replan moving goals, empty/distant routes and genuinely blocked units.
		var previous_goal:Vector2=state.get("nav_goal",Vector2.INF)
		var previous_position:Vector2=state.get("nav_position",Vector2.INF)
		var goal_changed:=previous_goal.distance_squared_to(destination)>128.0*128.0
		var stuck:=previous_position.distance_squared_to(actor.position)<20.0*20.0
		var route_missing:=actor.path.is_empty() and actor.position.distance_squared_to(destination)>100.0*100.0
		var displaced:bool=not world.city.grid.jumping_enabled and not actor.path.is_empty() and actor.position.distance_squared_to(actor.path[0])>384.0*384.0
		if goal_changed or stuck or route_missing or displaced:
			if world.path_budget>0:
				actor.path=world.city.route(actor.position,destination)
				state.nav_goal=destination;state.nav_position=actor.position
				actor.path_refresh=1.0+float(actor.actor_id%7)*0.1
				world.path_budget-=1;world.paths_computed+=1
		else:
			state.nav_position=actor.position
			actor.path_refresh=1.0+float(actor.actor_id%7)*0.1
	while not actor.path.is_empty() and actor.position.distance_to(actor.path[0]) < 55: actor.path.remove_at(0)
	if not actor.path.is_empty():
		if actor.in_space:
			# Look past short grid segments already crossed between decisions.
			var index := mini(actor.path.size() - 1, 6)
			while index > 0 and not world.line_clear(actor.position, actor.path[index]):
				index -= 1
			return space_approach(actor, state, actor.path[index])
		move = actor.position.direction_to(actor.path[0])
	return move

# The motor uses exponential drag. With no thrust the remaining displacement
# is approximately velocity * tau. Steer the predicted stop point to the goal.
static func space_drag(actor: WarCombatActor) -> float:
	var motor := actor.motor
	var tau := motor.vehicle_inertia if motor.vehicle_inertia >= 0 else 0.32
	if motor.vehicle_type == "aircraft": return tau * 3.75
	if motor.vehicle_type == "ship": return tau * 2.2
	return tau * (2.5 if actor.abilities.flying else 2.0)

static func space_approach(actor: WarCombatActor, state: Dictionary, goal: Vector2) -> Vector2:
	var offset := goal - actor.position
	var tau := space_drag(actor)
	var correction := offset - actor.velocity * tau
	var motor := actor.motor
	var clearance := offset.length()
	var cruise := motor.speeds[6] * 1.25 * motor.terrain_mobility()
	var stopping := maxf(cruise * 1.5, actor.velocity.length()) * (tau + 0.32)
	state.braking = clearance < stopping or correction.dot(offset) <= 0
	if clearance < 44 or correction.length_squared() < 16 * 16:
		return Vector2.ZERO
	var throttle := clampf(correction.length() / maxf(55, motor.speeds[0] * 0.65), 0, 1)
	return correction.normalized() * throttle
