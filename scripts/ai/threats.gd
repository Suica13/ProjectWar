extends RefCounted
const Flights = preload("res://scripts/components/projectile_system.gd")
const NO_SHELLS := []
const NO_MORTAR := {}

static func prepare(ai) -> void:
	var cells: Dictionary = ai.projectile_cells
	var pressure: Dictionary = ai.target_pressure
	cells.clear()
	pressure.clear()
	for state in ai.memory.values():
		var target = state.get("target")
		if is_instance_valid(target) and target.hp > 0: pressure[target.actor_id] = int(pressure.get(target.actor_id, 0)) + 1
	for projectile: Flights.Shot in ai.world.projectiles:
		if projectile.life <= 0: continue
		var origin:Vector2=projectile.destination if projectile.ground else projectile.position
		var future:Vector2=origin if projectile.ground else origin+projectile.direction*projectile.speed*minf(0.55,projectile.life)
		var margin:float=float(projectile.weapon.get("mortar",NO_MORTAR).get("blastRadius",150))+60 if projectile.ground else 100.0
		var first := Vector2i(((origin.min(future)-Vector2.ONE*margin)/320).floor())
		var last := Vector2i(((origin.max(future)+Vector2.ONE*margin)/320).floor())
		for x in range(first.x, last.x + 1):
			for y in range(first.y, last.y + 1):
				var cell := Vector2i(x, y)
				var bucket = cells.get(cell)
				if bucket == null: cells[cell] = [projectile]
				else: bucket.append(projectile)

static func avoid_projectiles(ai, actor: WarCombatActor, probe_only:=false) -> Vector2:
	var result := Vector2.ZERO
	for projectile: Flights.Shot in ai.projectile_cells.get(Vector2i((actor.position / 320).floor()), NO_SHELLS):
		if projectile.life<=0 or not is_instance_valid(projectile.owner) or projectile.owner.team == actor.team: continue
		if projectile.ground:
			var offset: Vector2 = actor.position - projectile.destination
			var radius := float(projectile.weapon.get("mortar", NO_MORTAR).get("blastRadius", 150)) + 60
			if projectile.life < 1.2 and offset.length_squared() < radius * radius:
				if probe_only:return Vector2.ONE
				result += offset.normalized() * (1 - offset.length() / radius)
			continue
		var offset: Vector2 = actor.position - projectile.position
		var speed: Vector2 = projectile.direction * projectile.speed - actor.velocity
		var time := clampf(offset.dot(speed) / maxf(1, speed.length_squared()), 0, 0.45)
		var miss: Vector2 = offset - speed * time
		if miss.length_squared() > 8100: continue
		if probe_only:return Vector2.ONE
		var side: Vector2 = projectile.direction.orthogonal()
		if side.dot(offset) < 0: side = -side
		result += side * (1 - miss.length() / 90) * (1 - time)
	return result.limit_length()
