extends Node
var world
var memory: Dictionary = {}
var formation_choices: Dictionary = {}
var projectile_cells: Dictionary = {}
var target_pressure: Dictionary = {}

func think(actor) -> void:
	world.ai_updates += 1
	if not memory.has(actor.actor_id): memory[actor.actor_id] = {"target": null, "rethink": 0.0}
	var state: Dictionary = memory[actor.actor_id]
	var target = state.target
	if not is_instance_valid(target) or target.hp <= 0 or world.elapsed > state.rethink:
		var best := INF
		target = null
		for enemy in world.spatial.nearby(actor.position, 2200):
			if enemy.team == actor.team: continue
			var score: float = actor.position.distance_squared_to(enemy.position) * (0.7 + enemy.hp / maxf(1, enemy.attributes.hp)) * (1 + 0.12 * int(target_pressure.get(enemy.actor_id, 0)))
			if score < best: best = score; target = enemy
		state.target = target
		state.rethink = world.elapsed + 0.5 + float(actor.actor_id % 7) * 0.05
	var destination := Vector2(Session.city.width, Session.city.height)/2
	if not world.control_points.is_empty():
		var choices: Array = world.control_points.filter(func(point): return int(point.owner) != actor.team)
		if not choices.is_empty():
			var point: Dictionary = choices[actor.actor_id % choices.size()]
			destination = Vector2(point.x, point.y)
	var retreat: bool = state.get("retreat", false)
	if actor.hp < actor.attributes.hp * 0.25 or actor.energy < 40: retreat = true
	if actor.hp >= actor.attributes.hp * 0.95 and actor.energy >= actor.attributes.en * 0.9: retreat = false
	state.retreat = retreat
	if retreat:
		destination = world.repair_destination(actor)
	var aim := Vector2.from_angle(actor.facing)
	var move := Vector2.ZERO
	var fire := false
	var secondary := false
	var guard := false
	var selected: int = actor.slot
	var clear := false
	var distance := INF
	if target != null:
		var offset: Vector2 = target.position - actor.position
		distance = offset.length()
		clear = world.line_clear(actor.position, target.position)
		var best := -INF
		for raw_index in actor.model.main_slots:
			var index := int(raw_index)
			var w: Dictionary = actor.weapon_data(index)
			var melee: bool = not w.get("combos", []).is_empty()
			var reach := float(w.get("tuning", {}).get("range", 150))
			var available: bool = not actor.arsenal.locked[index] and actor.arsenal.reloads[index] <= 0 and (actor.capacity(index) == 0 or actor.ammo[index] > 0)
			if not available or w.get("energyMode", "") not in ["heat", "magazine", "none"] and actor.energy < float(w.get("energyCost", 0)): continue
			var value := float(w.get("damage", 0)) / maxf(0.2, float(w.get("tuning", {}).get("interval", 1)))
			if melee: value *= 3 if distance < reach + 40 else 0.01
			elif distance > reach: value *= 0.1
			if actor.arsenal.weapon_ready[index] > 0: value *= 0.25
			if value > best: best = value; selected = index
		var weapon: Dictionary = actor.weapon_data(selected)
		var speed := float(weapon.get("tuning", {}).get("speed", 0))
		aim = offset + target.velocity * minf(0.6, distance / maxf(500, speed))
		var reach := float(weapon.get("tuning", {}).get("range", 150))
		var melee: bool = not weapon.get("combos", []).is_empty()
		var desired := minf(900, reach * 0.65) if not melee else reach * 0.65
		fire = clear and distance < reach + 20 and Vector2.from_angle(actor.facing).dot(offset.normalized()) > (0.5 if melee else 0.92)
		if weapon.get("fireMode", "auto") != "auto" and float(weapon.get("chargeSeconds", 0)) == 0:
			fire = fire and not actor.fire_held
		if float(weapon.get("lockSeconds", 0)) > 0: fire = fire and actor.arsenal.lock_progress[selected] >= 1
		if actor.arsenal.charge >= float(weapon.get("chargeSeconds", 0)) and actor.arsenal.charge > 0: fire = false
		if actor.secondary_slot >= 0:
			var secondary_weapon: Dictionary = actor.weapon_data(actor.secondary_slot)
			secondary = clear and distance < float(secondary_weapon.get("tuning", {}).get("range", 800)) and not actor.arsenal.secondary_held
		guard = distance < 250 and target.arsenal.melee_active() and not actor.arsenal.melee_active()
		if not retreat:
			destination = target.position
			if clear:
				if distance > desired + 100: move = offset.normalized()
				elif distance < desired - 140 and not melee: move = -offset.normalized()
				else: move = offset.normalized().orthogonal() * (1 if actor.actor_id % 2 else -1) * 0.65
	if not clear or retreat or target == null:
		if actor.path_refresh <= 0 and world.path_budget > 0:
			actor.path = world.city.route(actor.position, destination)
			actor.path_refresh = 1.0 + float(actor.actor_id % 7) * 0.1
			world.path_budget -= 1; world.paths_computed += 1
		while not actor.path.is_empty() and actor.position.distance_to(actor.path[0]) < 55: actor.path.remove_at(0)
		if not actor.path.is_empty(): move = actor.position.direction_to(actor.path[0])
		if target == null: aim = move
	var danger := avoid_projectiles(actor)
	if danger.length_squared() > 0.01 and not retreat:
		move = (move + danger * 1.5).limit_length()
		if actor.shield_hp > 0 and move.length_squared() < 0.1: guard = true
	var separation := Vector2.ZERO
	for neighbor in world.spatial.nearby(actor.position, 110):
		if neighbor == actor: continue
		var offset: Vector2 = actor.position - neighbor.position
		if offset.length_squared() > 1: separation += offset.normalized() * (1 - offset.length() / 110)
	move = (move + separation * 1.2).limit_length()
	var repairing: bool = retreat and actor.position.distance_to(destination) < 350
	if repairing: move = Vector2.ZERO; fire = false; secondary = false; guard = false
	var system: Dictionary = actor.abilities.system_spec()
	var wants_system: bool = target != null and actor.hp < actor.attributes.hp*0.65 and actor.abilities.cooldown <= 0 and actor.abilities.active.is_empty() and not system.is_empty() and actor.hp > actor.attributes.hp*float(system.get("minHp",0)) and actor.energy >= float(system.get("enCost",0))
	if wants_system: fire = false; secondary = false; guard = false
	world.submit_command(actor.actor_id, {"move": move, "aim": aim, "target": target.position if target != null else destination, "fire": fire and not guard,
		"secondary": secondary and not guard, "slot": selected, "guard": guard,
		"boost": not repairing and not guard and not actor.boost_exhausted and actor.boost_heat < float(actor.model.unit.get("boostCapacity", 100)) * 0.8 and (retreat or distance > 700 or danger.length_squared() > 0.1),
		"system": wants_system,
		"flight": target != null and not actor.abilities.flying and not actor.boost_exhausted and actor.boost_heat < float(actor.model.unit.get("boostCapacity",100))*0.35 and actor.abilities.form_cooldown == 0,
		"reload": actor.capacity(selected) > 0 and actor.ammo[selected] < actor.capacity(selected) * (0.4 if target == null else 0.01)})
func make_formation(team: int, serial: int) -> Array:
	if not formation_choices.has(team):
		var choices: Array = []
		var faction: String = Session.Factions.team_key(Session.room, team)
		for entry in Catalog.entries:
			if entry.get("wip", false) or Session.room.get("faction", false) and not Session.Factions.matches(entry.tags, faction): continue
			for kit in entry.get("ai_kits", entry.kits) if not entry.get("ai_kits", []).is_empty() else entry.kits:
				var config: Dictionary = Session.default_config(entry.id)
				config.kit = kit.id
				if Session.city.get("environment", "") == "space" and float(Session.model(config).unit.get("stats",{}).get("adaptability",{}).get("space",0)) < 90: continue
				var cost := Session.loadout_cost(config)
				var cap := int(Session.room.get("unit_cost_limit", 0))
				if cap <= 0 or cost <= cap: choices.append(config)
		formation_choices[team] = choices
	var result: Array = []
	var budget := int(Session.room.get("formation_cost_limit", 0))
	if budget <= 0: budget = 2147483647
	var random := RandomNumberGenerator.new()
	random.seed = 79000 + serial * 101 + team * 7
	for slot in range(4):
		var eligible: Array = formation_choices[team].filter(func(config): return Session.loadout_cost(config) <= budget)
		if eligible.is_empty(): result.append({}); continue
		var config: Dictionary = eligible[random.randi_range(0, eligible.size() - 1)].duplicate(true)
		budget -= Session.loadout_cost(config); result.append(config)
	if result[0].is_empty(): result[0] = Session.default_config("RGM_79" if team == 0 else "MS_06F")
	return result

func prepare() -> void:
	projectile_cells.clear(); target_pressure.clear()
	for state in memory.values():
		var target = state.get("target")
		if is_instance_valid(target) and target.hp > 0: target_pressure[target.actor_id] = int(target_pressure.get(target.actor_id, 0)) + 1
	for projectile in world.projectiles:
		if projectile.life <= 0: continue
		var future: Vector2 = projectile.position + projectile.direction * projectile.speed * 0.45
		var first := Vector2i((Vector2(projectile.position).min(future) - Vector2.ONE * 100) / 320)
		var last := Vector2i((Vector2(projectile.position).max(future) + Vector2.ONE * 100) / 320)
		for x in range(first.x, last.x + 1):
			for y in range(first.y, last.y + 1):
				var cell := Vector2i(x, y)
				if not projectile_cells.has(cell): projectile_cells[cell] = []
				projectile_cells[cell].append(projectile)

func avoid_projectiles(actor) -> Vector2:
	var result := Vector2.ZERO
	for projectile in projectile_cells.get(Vector2i(actor.position / 320), []):
		if projectile.owner.team == actor.team: continue
		if projectile.ground:
			var offset: Vector2 = actor.position - projectile.destination
			var radius := float(projectile.weapon.get("mortar", {}).get("blastRadius", 150)) + 60
			if offset.length() < radius and projectile.life < 1.2: result += offset.normalized() * (1 - offset.length() / radius)
			continue
		var offset: Vector2 = actor.position - projectile.position
		var speed: Vector2 = projectile.direction * projectile.speed - actor.velocity
		var time := clampf(offset.dot(speed) / maxf(1, speed.length_squared()), 0, 0.45)
		var miss: Vector2 = offset - speed * time
		if miss.length_squared() > 8100: continue
		var side: Vector2 = projectile.direction.orthogonal()
		if side.dot(offset) < 0: side = -side
		result += side * (1 - miss.length() / 90) * (1 - time)
	return result.limit_length()
