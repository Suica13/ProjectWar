extends Node
var world: WarBattleWorld
var memory: Dictionary = {}
# Think runs serially; targeting and separation reuse the same scratch buffer.
var nearby_actors: Array[WarCombatActor] = []
var formation_choices: Dictionary = {}
var formation_costs: Dictionary = {}
var projectile_cells: Dictionary = {}
var target_pressure: Dictionary = {}

func think(actor: WarCombatActor) -> void:
	world.ai_updates += 1
	if not memory.has(actor.actor_id): memory[actor.actor_id] = {"target": null, "rethink": 0.0, "personality": actor.actor_id % 3, "next_tackle": world.elapsed + 20.0 + float(actor.actor_id % 13)}
	var state: Dictionary = memory[actor.actor_id]
	var personality: int = int(state.get("personality", actor.actor_id % 3)) # 0 melee, 1 ranged, 2 survival
	if world.elapsed < float(state.get("next_decision", 0)): return
	state.next_decision = world.elapsed + (0.18 if personality == 0 else 0.22 if personality == 1 else 0.32)
	var target = state.target
	if (target != null and (not is_instance_valid(target) or target.hp <= 0)) or world.elapsed >= state.rethink:
		var best := INF
		target = null
		world.spatial.query_into(nearby_actors, actor.position, 1380)
		for enemy in nearby_actors:
			if enemy.team == actor.team or enemy.hp <= 0 or not in_sight(actor, enemy): continue
			var score: float = actor.position.distance_squared_to(enemy.position) * (0.7 + enemy.hp / maxf(1, enemy.attributes.hp)) * (1 + 0.12 * int(target_pressure.get(enemy.actor_id, 0)))
			if score < best: best = score; target = enemy
		if target != state.target: state.fire_after = world.elapsed + (0.48 if personality == 0 else 0.65 if personality == 1 else 0.85) + float(actor.actor_id % 5)*0.07
		state.target = target
		state.rethink = world.elapsed + (0.7 if personality == 0 else 0.9 if personality == 1 else 1.2) + float(actor.actor_id % 7) * 0.07
	if world.operation!=null and actor.team==1 and actor.spawn_index<8 and target!=null:
		var post:Vector2=world.operation.enemy_home(actor.spawn_index)
		if actor.position.distance_to(post)>720 or target.position.distance_to(post)>950:target=null
	var objective: Dictionary = world.operation.objective(actor,target) if world.operation!=null else attack_objective(actor)
	var destination: Vector2 = objective.position
	var retreat: bool = state.get("retreat", false)
	var ranged_empty := true
	var has_ranged := false
	for index in actor.arsenal.simulated_slots:
		if actor.capacity(index) <= 0: continue
		has_ranged = true
		if actor.ammo[index] > 0 or actor.arsenal.reserves[index] > 0: ranged_empty = false
		if actor.ammo[index] == 0 and actor.arsenal.reserves[index] > 0: actor.arsenal.reload_weapon(index)
	if actor.hp < actor.attributes.hp * (0.18 if personality == 0 else 0.3 if personality == 1 else 0.42) or has_ranged and ranged_empty: retreat = true
	if actor.hp >= actor.attributes.hp * (0.85 if personality == 2 else 0.95) and not (has_ranged and ranged_empty): retreat = false
	if world.operation!=null:retreat=false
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
		clear = in_sight(actor, target) and world.line_clear(actor.position, target.position) and world.elapsed >= float(state.get("fire_after", 0))
		var armed_ranged := has_ranged_ammo(actor)
		var approach_reach := 0.0
		var best := -INF
		for raw_index in actor.model.main_slots:
			var index := int(raw_index)
			var w: Dictionary = actor.weapon_data(index)
			var melee: bool = not w.get("combos", []).is_empty()
			var reach := float(w.get("tuning", {}).get("range", 150))
			if melee:
				approach_reach = maxf(approach_reach, melee_engage_range(w))
				if armed_ranged and distance > melee_engage_range(w): continue
			var available: bool = not actor.arsenal.locked[index] and actor.arsenal.reloads[index] <= 0 and (actor.capacity(index) == 0 or actor.ammo[index] > 0 or w.get("heat") is Dictionary and actor.arsenal.reserves[index] > 0)
			if not available and (melee or actor.ammo[index] + actor.arsenal.reserves[index] <= 0): continue
			var value := float(w.get("damage", 0)) / maxf(0.2, float(w.get("tuning", {}).get("interval", 1)))
			if not available: value *= 0.001
			if melee: value *= (5.0 if personality == 0 else 1.6 if personality == 1 else 2.6) if distance <= melee_engage_range(w) else 0.01
			elif distance > reach: value *= 0.1
			elif personality == 1: value *= 1.35
			if index == actor.slot: value *= 1.2
			if value > best: best = value; selected = index
		var usable: bool = not actor.arsenal.locked[actor.slot] and actor.arsenal.reloads[actor.slot] <= 0 and (actor.capacity(actor.slot) == 0 or actor.ammo[actor.slot] > 0 or actor.weapon_data().get("heat") is Dictionary and actor.arsenal.reserves[actor.slot] > 0)
		if armed_ranged and not actor.weapon_data().get("combos", []).is_empty() and distance > melee_engage_range(actor.weapon_data()) and not actor.arsenal.melee_active(): usable = false
		if usable and (actor.arsenal.switch_remaining > 0 or actor.arsenal.attacking() or world.elapsed < float(state.get("weapon_until", 0))): selected = actor.slot
		if selected != actor.slot:
			var next: Dictionary = actor.weapon_data(selected)
			state.weapon_until = world.elapsed + maxf(0.8, float(next.get("tuning",{}).get("switchTime",0.2)) + maxf(float(next.get("chargeSeconds",0)),float(next.get("lockSeconds",0))) + 0.25)
		var weapon: Dictionary = actor.weapon_data(selected)
		var speed := float(weapon.get("tuning", {}).get("speed", 0))
		aim = offset + target.velocity * minf(0.4, distance / maxf(500, speed)) * 0.65
		aim = aim.rotated(deg_to_rad(3.5) * sin(world.elapsed*1.7 + actor.actor_id*2.39))
		var reach := float(weapon.get("tuning", {}).get("range", 150))
		var melee: bool = not weapon.get("combos", []).is_empty()
		var desired := minf(950, reach * (0.52 if personality == 0 else 0.78 if personality == 1 else 0.72)) if not melee else reach * 0.65
		if armed_ranged and approach_reach > 0 and distance > approach_reach and personality == 0: desired = approach_reach * 0.65
		fire = (not melee or not actor.order_fire) and clear and distance < (melee_engage_range(weapon) if melee else reach + 20) and Vector2.from_angle(actor.facing).dot(offset.normalized()) > (0.5 if melee else 0.92)
		if weapon.get("fireMode", "auto") != "auto" and float(weapon.get("chargeSeconds", 0)) == 0:
			fire = fire and not actor.fire_held
		if float(weapon.get("lockSeconds", 0)) > 0: fire = fire and actor.arsenal.lock_progress[selected] >= 1
		if actor.arsenal.charge >= float(weapon.get("chargeSeconds", 0)) and actor.arsenal.charge > 0: fire = false
		if actor.secondary_slot >= 0:
			var secondary_weapon: Dictionary = actor.weapon_data(actor.secondary_slot)
			secondary = clear and distance < float(secondary_weapon.get("tuning", {}).get("range", 800)) and not actor.arsenal.secondary_held
		guard = distance < (340 if personality == 1 else 290) and target.arsenal.melee_active() and not actor.arsenal.melee_active()
		if not retreat:
			destination = target.position
			if clear:
				if distance > desired + 100:
					move = offset.normalized()
					if personality == 2 and distance < 1200:
						var flank_side := 1.0 if actor.actor_id % 2 else -1.0
						move = (move * 0.6 + move.orthogonal() * flank_side * 0.8).normalized()
				elif distance < desired - 140 and not melee: move = -offset.normalized()
				else: move = offset.normalized().orthogonal() * (1 if actor.actor_id % 2 else -1) * 0.65
	if not clear or retreat or target == null:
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
		if target == null: aim = move
	if target == null and not retreat and objective.hq:
		var offset: Vector2 = destination - actor.position
		var best := -INF
		for raw in actor.model.main_slots:
			var index := int(raw)
			var weapon: Dictionary = actor.weapon_data(index)
			if not weapon.get("combos", []).is_empty() or weapon.has("mortar") or float(weapon.get("lockSeconds",0))>0: continue
			if actor.arsenal.locked[index] or actor.arsenal.reloads[index] > 0: continue
			if actor.capacity(index) > 0 and actor.ammo[index] <= 0: continue
			if weapon.get("heat") is Dictionary and actor.arsenal.reserves[index] <= 0: continue
			var reach := float(weapon.get("tuning", {}).get("range", 0))
			if offset.length() > minf(1200, reach): continue
			var score := float(weapon.get("damage", 0)) / maxf(0.2, float(weapon.get("tuning", {}).get("interval", 1)))
			if score > best: best=score; selected=index
		if best > -INF and world.line_clear(actor.position,destination-offset.normalized()*275):
			aim=offset; move=Vector2.ZERO
			fire=Vector2.from_angle(actor.facing).dot(offset.normalized())>0.95
			var gun: Dictionary=actor.weapon_data(selected)
			if gun.get("fireMode","auto")!="auto" and float(gun.get("chargeSeconds",0))==0:fire=fire and not actor.fire_held
			if actor.arsenal.charge >= float(gun.get("chargeSeconds",0)) and actor.arsenal.charge>0: fire=false
	var danger := avoid_projectiles(actor)
	# Commit to one avoidance side briefly instead of flipping with every projectile.
	if danger.length_squared() > 0.01:
		if world.elapsed >= float(state.get("avoid_until", 0)):
			state.avoid_direction = danger.normalized(); state.avoid_until = world.elapsed + 0.7
		danger = Vector2(state.get("avoid_direction", danger)) * danger.length()
	if danger.length_squared() > 0.01 and not retreat:
		move = (move + danger * (1.2 if personality == 0 else 2.0 if personality == 1 else 1.7)).limit_length()
		if actor.shield_hp > 0 and move.length_squared() < 0.1: guard = true
	var separation := Vector2.ZERO
	world.spatial.query_into(nearby_actors, actor.position, 110)
	for neighbor in nearby_actors:
		if neighbor == actor: continue
		var offset: Vector2 = actor.position - neighbor.position
		if offset.length_squared() > 1: separation += offset.normalized() * (1 - offset.length() / 110)
	move = (move + separation * 1.2).limit_length()
	var repairing: bool = retreat and actor.position.distance_to(destination) < 350
	if repairing: move = Vector2.ZERO; fire = false; secondary = false; guard = false
	var system: Dictionary = actor.abilities.system_spec()
	var wants_system: bool = target != null and actor.hp < actor.attributes.hp*0.65 and actor.abilities.cooldown <= 0 and actor.abilities.active.is_empty() and not system.is_empty() and actor.hp > actor.attributes.hp*float(system.get("minHp",0))
	if wants_system: fire = false; secondary = false; guard = false
	var fuel := float(actor.model.unit.get("boostCapacity", 100))
	var melee_chase: bool = target != null and not actor.weapon_data(selected).get("combos", []).is_empty() and distance > 100
	var needs_boost: bool = not repairing and move.length_squared() > 0.04 and (retreat or distance > 700 or melee_chase or danger.length_squared() > 0.1)
	var boosting := update_boost(state, world.elapsed, needs_boost, actor.stun_remaining > 0 or actor.arsenal.action_locked() or actor.entry_remaining > 0 or actor.abilities.evasion > 0 or actor.boost_exhausted or actor.boost_heat >= fuel * 0.85 or repairing or move.length_squared() <= 0.04, actor.boost_heat <= fuel * 0.3)
	# Do not reverse a boost burst every decision when avoidance vectors fluctuate.
	if boosting:
		var previous: Vector2 = state.get("boost_direction", move)
		var dt := clampf(world.elapsed - float(state.get("steer_time", world.elapsed)), 0.0, 0.2)
		if previous.length_squared() > 0.01 and move.length_squared() > 0.01:
			move = previous.normalized().rotated(clampf(previous.angle_to(move), -PI * dt, PI * dt)) * move.length()
		state.boost_direction = move
	else:
		state.erase("boost_direction")
	state.steer_time = world.elapsed
	var tackle: bool = world.elapsed >= float(state.get("next_tackle", 0)) and target != null and clear and not retreat and distance <= WarCombatActor.RADIUS * 3.0 and target.arsenal.melee_active() and actor.tackle_cooldown <= 0 and not actor.boost_exhausted and world.melee_system.tackle_grade(actor) > 0 and Vector2.from_angle(actor.facing).dot(actor.position.direction_to(target.position)) > 0.7 and randf() < 0.002
	if tackle: state.next_tackle = world.elapsed + 45.0 + float(actor.actor_id % 16)
	world.submit_ai_command(actor.actor_id, {"tackle": tackle,"move": move, "aim": aim, "target": actor.position + aim if target != null else destination, "fire": fire and not guard,
		"secondary": secondary and not guard, "slot": selected, "guard": guard,
		"boost": boosting,
		"system": wants_system,
		"flight": target != null and not actor.abilities.flying and not actor.boost_exhausted and actor.boost_heat < float(actor.model.unit.get("boostCapacity",100))*0.35 and actor.abilities.form_cooldown == 0,
		"reload": actor.capacity(selected) > 0 and actor.ammo[selected] < actor.capacity(selected) * (0.4 if target == null else 0.01)})
func make_formation(team: int, serial: int) -> Array:
	if not formation_choices.has(team):
		var choices: Array = []
		var costs := PackedInt32Array()
		var faction: String = Session.Factions.team_key(Session.room, team)
		for entry in Catalog.entries:
			if entry.get("wip", false) or Session.room.get("faction", false) and not Session.Factions.matches(entry.tags, faction): continue
			for kit in entry.get("ai_kits", entry.kits) if not entry.get("ai_kits", []).is_empty() else entry.kits:
				var config: Dictionary = Session.default_config(entry.id)
				config.kit = kit.id
				config.ai_preset = true
				if not terrain_eligible(Session.model(config).unit): continue
				var cost := Session.loadout_cost(config)
				var cap := int(Session.room.get("unit_cost_limit", 0))
				if cap <= 0 or cost <= cap: choices.append(config); costs.append(cost)
		formation_choices[team] = choices; formation_costs[team] = costs
	var result: Array = []
	var budget := int(Session.room.get("formation_cost_limit", 0))
	if budget <= 0: budget = 2147483647
	var random := RandomNumberGenerator.new()
	random.seed = 79000 + serial * 101 + team * 7
	var choices: Array = formation_choices[team]
	var costs: PackedInt32Array = formation_costs[team]
	for slot in range(4):
		var selected := -1
		if int(Session.room.get("formation_cost_limit",0)) <= 0:
			if not choices.is_empty(): selected = random.randi_range(0,choices.size()-1)
		else:
			var eligible := PackedInt32Array()
			for index in range(choices.size()):
				if costs[index] <= budget: eligible.append(index)
			if not eligible.is_empty(): selected = eligible[random.randi_range(0,eligible.size()-1)]
		if selected < 0: result.append({}); continue
		budget -= costs[selected]; result.append(choices[selected].duplicate(true))
	if result[0].is_empty() and not choices.is_empty(): result[0] = choices[0].duplicate(true)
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

func avoid_projectiles(actor: WarCombatActor) -> Vector2:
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

# Fixed combat perception, independent of any client camera or zoom.
func in_sight(actor: WarCombatActor, target: WarCombatActor) -> bool:
	var offset := (target.position - actor.position).abs()
	return offset.x <= 1200 and offset.y <= 675

static func terrain_eligible(unit: Dictionary) -> bool:
	var terrain := "space" if Session.city.get("environment", "") == "space" else "ground"
	return float(unit.get("stats", {}).get("adaptability", {}).get(terrain, 0)) >= 90

static func melee_engage_range(weapon: Dictionary) -> float:
	var combos: Array = weapon.get("combos", [])
	var travel := 0.0 if combos.is_empty() else float(combos[0].get("additionalMovementBaseDistance", 0)) * 26.0
	return float(weapon.get("tuning", {}).get("range", 150)) + travel + 80.0

static func has_ranged_ammo(actor: WarCombatActor) -> bool:
	for index in actor.arsenal.simulated_slots:
		if actor.weapon_data(index).get("combos", []).is_empty() and actor.capacity(index) > 0 and actor.ammo[index] + actor.arsenal.reserves[index] > 0: return true
	return false

# AI boost pulses must never resemble the player's 0.3 s double-tap dodge.
static func update_boost(state: Dictionary, now: float, requested: bool, stop: bool, ready: bool) -> bool:
	var boosting: bool = state.get("boost", false)
	if boosting and (stop or not requested and now >= float(state.get("boost_hold_until", 0))):
		boosting = false
		state.boost_restart_at = now + 0.6
	elif not boosting and requested and not stop and ready and now >= float(state.get("boost_restart_at", 0)):
		boosting = true
		state.boost_hold_until = now + 0.45
	state.boost = boosting
	return boosting

func attack_objective(actor: WarCombatActor) -> Dictionary:
	var goal := Vector2(Session.city.width, Session.city.height)/2
	var nearest := INF
	var found := false
	for base in Session.city.bases:
		if int(base.owner)==actor.team or not world.city.base_alive(base): continue
		var pos := Vector2(base.x,base.y)
		var distance := actor.position.distance_squared_to(pos)
		if distance < nearest: nearest=distance;goal=pos;found=true
	var route := goal-actor.position
	var capture: Dictionary={}
	var detour := INF
	for point in world.control_points:
		if int(point.owner)==actor.team: continue
		var pos := Vector2(point.x,point.y)
		var along := (pos-actor.position).dot(route)/maxf(1,route.length_squared())
		if along < -0.1 or along > 1.1: continue
		var extra := actor.position.distance_to(pos)+pos.distance_to(goal)-route.length()
		if extra > 700: continue
		var score := actor.position.distance_to(pos)+extra
		if score < detour: detour=score;capture=point
	if not capture.is_empty():return {"position":Vector2(capture.x,capture.y),"hq":false}
	return {"position":goal,"hq":found}
