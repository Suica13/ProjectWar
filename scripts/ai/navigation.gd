extends RefCounted
static func follow(world, actor: WarCombatActor, state: Dictionary, destination: Vector2) -> Vector2:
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
	if not actor.path.is_empty(): move = actor.position.direction_to(actor.path[0])
	return move
