extends RefCounted
const MAX_SENSOR_RANGE := 3600.0
static func perception_radius(actor: WarCombatActor) -> float:
	return clampf(actor.arsenal.sensor_reach, 1380.0, MAX_SENSOR_RANGE)
static func in_sight(actor: WarCombatActor, target: WarCombatActor) -> bool:
	return in_range(actor,target,perception_radius(actor)) and actor.UnitEnvironment.can_shoot(actor,target)
static func in_range(actor:WarCombatActor,target:WarCombatActor,radius:float,fraction:=1.0)->bool:
	# Choose the sensor shape before scaling it. Half of a long-range sensor
	# can be below 1380, but it still uses a circle rather than the standard box.
	if radius>1380:
		var reach := radius * fraction
		return actor.position.distance_squared_to(target.position)<=reach*reach
	var offset:Vector2=(target.position-actor.position).abs()
	return offset.x<=1200.0*fraction and offset.y<=675.0*fraction
static func needs_search(state: Dictionary, now: float) -> bool:
	var target = state.get("target")
	return (target != null and (not is_instance_valid(target) or target.hp <= 0 or target.awaiting_deployment)) or now >= float(state.get("rethink",0))

static func choose(ai, actor: WarCombatActor, state: Dictionary, personality: int):
	var world=ai.world
	var target = state.target
	const NO_ORDER := {}
	var order:Dictionary=state.get("order",NO_ORDER)
	if order.get("kind","")=="attack":
		var id:=int(order.get("target",-1))
		if id>=0 and id<world.actors.size():
			var commanded=world.actors[id]
			if commanded.team!=actor.team and commanded.hp>0 and not commanded.awaiting_deployment:
				state.target=commanded;return commanded
	if needs_search(state,world.elapsed):
		target = world.spatial.native_grid.target_for(actor.actor_id, actor.position, actor.team,
				perception_radius(actor), ai.target_pressure, actor, actor.relief)
		if target != state.target: state.fire_after = world.elapsed + (0.48 if personality == 0 else 0.65 if personality == 1 else 0.85) + float(actor.actor_id % 5)*0.07
		state.target = target
		state.rethink = world.elapsed + (0.7 if personality == 0 else 0.9 if personality == 1 else 1.2) + float(actor.actor_id % 7) * 0.07
	if not order.is_empty() and order.kind=="hold" and target!=null and target.position.distance_squared_to(order.position)>float(order.radius)*float(order.radius):target=null
	return target
