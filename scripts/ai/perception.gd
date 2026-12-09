extends RefCounted
const MAX_SENSOR_RANGE := 3600.0
static func perception_radius(actor: WarCombatActor) -> float:
	var reach:=1380.0
	for index in actor.model.main_slots+actor.model.secondary_slots:
		var weapon:Dictionary=actor.weapon_data(int(index))
		if weapon.has("mortar") or weapon.get("category","")=="sniper" or str(weapon.get("template","")).begins_with("sniper_"):
			reach=maxf(reach,float(weapon.get("mortar",weapon.get("tuning",{})).get("range",0)))
	return minf(MAX_SENSOR_RANGE,reach)
static func in_sight(actor: WarCombatActor, target: WarCombatActor) -> bool:
	return in_range(actor,target,perception_radius(actor))
static func in_range(actor:WarCombatActor,target:WarCombatActor,radius:float)->bool:
	if radius>1380:return actor.position.distance_squared_to(target.position)<=radius*radius
	var offset:Vector2=(target.position-actor.position).abs()
	return offset.x<=1200 and offset.y<=675
static func choose(ai, actor: WarCombatActor, state: Dictionary, personality: int):
	var world=ai.world
	var target = state.target
	var order:Dictionary=state.get("order",{})
	if order.get("kind","")=="attack":
		var id:=int(order.get("target",-1))
		if id>=0 and id<world.actors.size():
			var commanded=world.actors[id]
			if commanded.team!=actor.team and commanded.hp>0 and not commanded.awaiting_deployment:
				state.target=commanded;return commanded
	if (target != null and (not is_instance_valid(target) or target.hp <= 0 or target.awaiting_deployment)) or world.elapsed >= state.rethink:
		var best := INF
		target = null
		var radius:=perception_radius(actor)
		world.spatial.query_into(ai.nearby_actors, actor.position, radius)
		for enemy in ai.nearby_actors:
			if enemy.team == actor.team or enemy.hp <= 0 or enemy.awaiting_deployment or not in_range(actor, enemy, radius): continue
			var score: float = actor.position.distance_squared_to(enemy.position) * (0.7 + enemy.hp / maxf(1, enemy.attributes.hp)) * (1 + 0.12 * int(ai.target_pressure.get(enemy.actor_id, 0)))
			if score < best: best = score; target = enemy
		if target != state.target: state.fire_after = world.elapsed + (0.48 if personality == 0 else 0.65 if personality == 1 else 0.85) + float(actor.actor_id % 5)*0.07
		state.target = target
		state.rethink = world.elapsed + (0.7 if personality == 0 else 0.9 if personality == 1 else 1.2) + float(actor.actor_id % 7) * 0.07
	if not order.is_empty() and order.kind=="hold" and target!=null and target.position.distance_squared_to(order.position)>float(order.radius)*float(order.radius):target=null
	return target
