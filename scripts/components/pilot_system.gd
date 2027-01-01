extends RefCounted
## Keep the player's actor ID stable across vehicle changes. Each driver can
## leave a hull behind. An abandoned hull can outlive the sortie that paid for it.
const PILOT := {"unit":"Pilot", "kit":"standard"}
const VENT := preload("res://assets/pilots/infantry/Effect_ExhaustGas_Double_1.png")
const START_SOUND := "res://assets/pilots/infantry/MS_Start_1.ogg"
const MONO_VENT := preload("res://assets/pilots/infantry/Effect_ExhaustGas_1.png")
const MONO_START := "res://assets/pilots/infantry/MS_Start_2.ogg"
const DOWN_SOUND := "res://assets/pilots/infantry/MS_Down_1.ogg"
const BOARD_RANGE := 120.0
const EXIT_DISTANCE := 64.0
var drivers: Array = []
var hulls: Dictionary = {}
var infantry: Dictionary = {}
var next_action: Dictionary = {}
# Actor IDs never change. Reserved hulls, abandoned hulls and their current
# occupants have separate lifetimes, including after the owner redeploys.
var abandoned := {} # hull ID -> team of last operator
var captured := {} # current driver ID -> physical hull ID
# Presence is a single outstanding COST debit. Survives changes of pilot/team.
var outstanding := {} # physical hull ID -> original sortie team
var sortie_costs := {} # original deployment, never the infantry or captured loadout

func snapshot() -> Dictionary:
	if drivers.is_empty(): return {}
	var reserved := {}
	for id in hulls: reserved[id] = hulls[id].actor_id
	return {"reserved":reserved,"outstanding":outstanding.duplicate(),"abandoned":abandoned.duplicate(),"captured":captured.duplicate(),"costs":sortie_costs.duplicate(),"next":next_action.duplicate()}

func sync_state(world, data: Dictionary) -> void:
	if data.is_empty(): return
	hulls.clear()
	for id in data.reserved:
		var index := int(data.reserved[id])
		if index >= 0 and index < world.actors.size() and world.actors[index].parked_by == int(id):
			hulls[int(id)] = world.actors[index]
			world.actors[index].team = world.actors[int(id)].team
	abandoned.clear()
	for index in data.abandoned:
		if index is int and index >= 0 and index < world.actors.size() and world.actors[index].parked_by >= 0:
			abandoned[index] = int(data.abandoned[index])
			world.actors[index].team = abandoned[index]
	outstanding = data.get("outstanding",{}).duplicate()
	captured = data.captured.duplicate()
	sortie_costs = data.costs.duplicate()
	next_action = data.get("next",{}).duplicate()

func can_transfer(world, driver, board: bool) -> bool:
	if not driver.sfs_unit.is_empty(): return false
	if world.ended or driver.parked_by >= 0 or not (driver.is_player or driver.owner_peer > 0): return false
	if driver.exit_remaining > 0 or board != driver.on_foot() or world.elapsed < next_action.get(driver.actor_id,0.0): return false
	if driver.hp <= 0 or driver.awaiting_deployment or driver.entry_remaining > 0 or driver.emergency_return_remaining >= 0: return false
	if driver.stun_remaining > 0 or not driver.clash.is_empty() or driver.tackle_remaining > 0 or driver.abilities.evasion > 0: return false
	return not (driver.arsenal.attacking() or driver.arsenal.action_locked() or driver.abilities.transformed or not driver.abilities.active.is_empty())

func boarding_target(world, driver, requested_id: int = -1) -> WarCombatActor:
	if not can_transfer(world,driver,true): return null
	var best: WarCombatActor
	var distance := BOARD_RANGE * BOARD_RANGE
	# Reservation tracks the original sortie, not boarding permission.
	var options := []
	if hulls.has(driver.actor_id): options.append(hulls[driver.actor_id])
	for owner in hulls:
		if owner != driver.actor_id: options.append(hulls[owner])
	for index in abandoned:
		options.append(world.actors[index])
	for hull in options:
		if requested_id >= 0 and hull.actor_id != requested_id: continue
		if hull.hp <= 0 or hull.exploded or hull.awaiting_deployment or hull.stun_remaining > 0: continue
		var d: float = driver.position.distance_squared_to(hull.position)
		if d > distance or (d == distance and best != null) or not world.line_clear(driver.position,hull.position): continue
		distance = d
		best = hull
	return best

func reserve_hull(world, driver):
	# A driver can leave another machine while their previous one is still in play.
	for i in drivers.size():
		if drivers[i] != driver.actor_id: continue
		var candidate = world.actors[world.actors.size()-drivers.size()+i]
		if not (candidate.awaiting_deployment or candidate.exploded) or captured.values().has(candidate.actor_id): continue
		abandoned.erase(candidate.actor_id)
		candidate.team = driver.team
		hulls[driver.actor_id] = candidate
		return candidate
	return allocate(world,driver)

func clear_sortie(world, actor) -> void:
	sortie_costs.erase(actor.actor_id)
	_retire_hulls(world,actor)

func _retire_hulls(world, actor) -> void:
	var id: int = actor.actor_id
	if captured.has(id):
		# Withdrawal removes the carried machine from play without a kill.
		var carried: int = captured[id]
		var owner = hulls.find_key(world.actors[carried])
		if owner != null: hulls.erase(owner)
		abandoned.erase(carried)
		outstanding.erase(carried)
		captured.erase(id)
	if hulls.has(id):
		var hull = hulls[id]
		if hull.hp > 0 or captured.values().has(hull.actor_id):
			# This driver's original may still be on the field with another pilot.
			abandoned[hull.actor_id] = hull.team
		else:
			outstanding.erase(hull.actor_id)
		hulls.erase(id)
	infantry.erase(id)
	next_action.erase(id)

func allocate(world, driver) -> WarCombatActor:
	var hull := WarCombatActor.new()
	hull.actor_id = world.actors.size()
	hull.team = driver.team
	hull.spawn_index = driver.spawn_index
	hull.parked_by = driver.actor_id
	hull.config = driver.config
	world.add_child(hull)
	hull.feedback.connect(world._feedback)
	hull.destroyed.connect(world._destroyed)
	hull.fired.connect(world._fire)
	world.actors.append(hull)
	hulls[driver.actor_id] = hull
	drivers.append(driver.actor_id)
	stow(hull)
	return hull

func stow(hull) -> void:
	hull.set_deployment_pending(true)
	hull.hp = 0
	hull.exploded = true
	hull.visual.hide()

func sync_drivers(world, ids: Array) -> bool:
	var initial: int = world.actors.size() - drivers.size()
	if ids.size() > 2048 or ids.size() < drivers.size(): return false
	for i in ids.size():
		var id := int(ids[i])
		if id < 0 or id >= initial: return false
		if i < drivers.size():
			if drivers[i] != id: return false
		else:
			allocate(world, world.actors[id])
	return true

func exit_point(world, actor) -> Vector2:
	# The vehicle navigation grid reserves 42 px around walls. Sweep the
	# pilot's actual footprint so a clear forward path is not rejected.
	var circle := CircleShape2D.new()
	circle.radius = WarCombatActor.PILOT_RADIUS
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = circle
	query.collision_mask = 1
	query.transform = Transform2D(0.0, actor.position)
	var space: PhysicsDirectSpaceState2D = world.get_world_2d().direct_space_state
	for angle in [0.0, PI/8, -PI/8, PI/4, -PI/4, PI/2, -PI/2, PI*0.75, -PI*0.75, PI]:
		var p: Vector2 = actor.position + Vector2.from_angle(actor.facing + angle) * EXIT_DISTANCE
		if not Rect2(32,32,Session.city.width-64,Session.city.height-64).has_point(p): continue
		query.motion = p - actor.position
		if space.cast_motion(query)[0] < 1.0: continue
		var free := true
		for other in world.actors:
			if other != actor and not other.awaiting_deployment and other.hp > 0 and other.position.distance_squared_to(Geometry2D.get_closest_point_to_segment(other.position, actor.position, p)) < 43 * 43:
				free = false
				break
		if free: return p
	return Vector2.INF

func transfer(world, driver, board: bool, requested_id: int = -1) -> bool:
	if not world.is_authority: return false
	var id: int = driver.actor_id
	var hull = hulls.get(id)
	if board:
		hull = boarding_target(world,driver,requested_id)
		if hull == null: return false
		if hull != hulls.get(id):
			captured[id] = hull.actor_id
			if hull.team != driver.team: world.damage_contributors.erase(hull.actor_id)
		infantry[id] = save_state(driver)
		# Retire the old collider before enlarging the pilot at the machine's anchor.
		var machine := save_state(hull)
		var anchor: Vector2 = hull.position
		driver.facing = hull.facing
		stow(hull)
		driver.position = anchor
		restore_state(driver, hull.config, machine)
		transfer_damage(world, hull.actor_id, id)
	else:
		if not can_transfer(world,driver,false) or driver.motor.vehicle_type in ["aircraft", "ship"] or driver.boosting: return false
		var p := exit_point(world, driver)
		if not p.is_finite(): return false
		if captured.has(id):
			hull = world.actors[captured[id]]
			captured.erase(id)
			var owner = hulls.find_key(hull)
			if owner == null:
				abandoned[hull.actor_id] = driver.team
				hull.team = driver.team
			else:
				hull.team = world.actors[owner].team
		else:
			sortie_costs[id] = score_identity(driver).cost
			if hull == null: hull = reserve_hull(world,driver)
			outstanding[hull.actor_id] = driver.team
		hull.position = driver.position
		hull.facing = driver.facing
		restore_state(hull, driver.config, save_state(driver))
		hull.visual.rotation = driver.facing
		hull.set_deployment_pending(false)
		hull.reset_physics_interpolation()
		transfer_damage(world, id, hull.actor_id)
		restore_state(driver, PILOT, infantry.get(id,{}))
		driver.exit_target = p
		driver.exit_remaining = driver.EXIT_WALK_TIME
		driver.facing = driver.position.angle_to_point(p)
		driver.order_aim = Vector2.from_angle(driver.facing)
		driver.update_exit_visual()
	driver.visual.rotation = driver.facing
	driver.reset_physics_interpolation()
	var machine_actor: WarCombatActor = driver if board else hull
	var clip := "EnterPilot" if board else "QuitPilot"
	if machine_actor.model.animations.has(clip):
		machine_actor.visual.play_attack(clip)
	present(world, machine_actor, board)
	next_action[id] = world.elapsed + float(machine_actor.model.animations.get(clip, {}).get("duration", 0.5))
	world.supply_idle[id] = 0.0
	world.supply_idle[hull.actor_id] = 0.0
	world.spatial.rebuild(world.actors)
	if world.network != null:
		world.network.owners.spawned(driver)
		world.network.owners.spawned(hull)
	return true

# Animation time and the deployment epoch already travel with the snapshot.
# Play the sound and attached exhaust only once per transition on each peer.
func present(world, machine: WarCombatActor, board: bool) -> void:
	if world.headless_worker: return
	machine.visual.rotation = machine.facing
	machine.visual.start_sensor_flash(board)
	var local: bool = machine == world.player or machine.parked_by == world.player.actor_id
	var zeon: bool = "ZEON" in machine.model.unit.get("tags", [])
	var start := MONO_START if zeon else START_SOUND
	GameAudio.play_at({"file":start if board else DOWN_SOUND, "volume":1.0 if board and zeon else 0.5},
		machine.position, world.player.position, "Sfx", 1.0, local)
	if not board: return
	var vent := Sprite2D.new()
	vent.name = "PilotExhaust"
	vent.texture = MONO_VENT if zeon else VENT
	vent.hframes = 6
	vent.scale = Vector2.ONE * (0.5 if zeon else 0.65)
	vent.position.x = 10.0 if zeon else 6.0
	# The two clouds already separate along local Y. The rig faces local +X.
	vent.z_index = 150
	machine.visual.attach_pilot_exhaust(vent)

func transfer_damage(world, from: int, to: int) -> void:
	world.damage_contributors.erase(to)
	if world.damage_contributors.has(from):
		world.damage_contributors[to] = world.damage_contributors[from]
		world.damage_contributors.erase(from)

func save_state(actor) -> Dictionary:
	var result := {}
	for field in ["hp","shield_hp","dp","boost_heat","boost_exhausted","slot","secondary_slot","tackle_cooldown","burn_remaining","elevation","submerged","over_water"]:
		result[field] = actor.get(field)
	for field in ["ammo","broken_parts","form_weapon_state"]:
		result[field] = actor.get(field).duplicate(true)
	for field in ["reserves","reloads","weapon_ready","heats","locked","barrels","supply_remainders"]:
		result[field] = actor.arsenal.get(field).duplicate(true)
	result.cooldown = actor.abilities.cooldown
	result.burn_owner = actor.health.burn_owner
	result.burn_weapon = actor.health.burn_weapon
	if actor.health.field != null: result.i_field = actor.health.field.charge
	return result

func restore_state(actor, config: Dictionary, state: Dictionary) -> void:
	actor.configure(config)
	actor.visual.show()
	actor.invulnerable = 0.0
	actor.entry_remaining = 0.0
	if state.is_empty(): return
	for field in state:
		match field:
			"reserves","reloads","weapon_ready","heats","locked","barrels","supply_remainders": actor.arsenal.set(field,state[field])
			"cooldown": actor.abilities.cooldown = state[field]
			"burn_owner","burn_weapon": actor.health.set(field,state[field])
			"i_field":
				if actor.health.field != null: actor.health.field.set_charge(state[field])
			_: actor.set(field,state[field])
	if not actor.broken_parts.is_empty(): actor.parts.refresh(actor)
	actor.visual.position.y = -actor.elevation
	actor.visual.weapon_slot = actor.slot
	actor.visual.shield_visible = actor.shield_hp > 0

# Credit the machine's original deployment even if its current operator
# boarded a captured hull. The pilot's personal repair timer is separate.
func score_identity(actor) -> Dictionary:
	var model: Dictionary = actor.model
	return model.get("sortie_identity", model)

func sortie_cost(actor) -> int:
	if sortie_costs.has(actor.actor_id): return int(sortie_costs[actor.actor_id])
	return int(score_identity(actor).cost)

func _settle_hull(world, index: int, loss: Dictionary) -> void:
	loss.debit = outstanding.has(index)
	loss.team = int(outstanding.get(index, loss.team))
	outstanding.erase(index)
	var owner = hulls.find_key(world.actors[index])
	if owner != null: hulls.erase(owner)

func on_death(world, actor) -> Dictionary:
	var id: int = actor.actor_id
	var loss := {"target":actor,"cost":score_identity(actor).cost,"debit":true,"team":actor.team}
	if actor.parked_by >= 0:
		_settle_hull(world,id,loss)
		abandoned.erase(id)
		return loss
	infantry.erase(id)
	if captured.has(id):
		# Score against the operator, debit only the original launch team.
		var carried: int = captured[id]
		_settle_hull(world,carried,loss)
		abandoned.erase(carried)
		captured.erase(id)
		_retire_hulls(world,actor)
	elif actor.on_foot():
		loss.debit = false
		if hulls.has(id):
			var hull = hulls[id]
			# The physical actor is stowed while someone else drives it.
			loss.target = hull
			loss.cost = sortie_cost(actor)
			_settle_hull(world,hull.actor_id,loss)
			abandoned[hull.actor_id] = actor.team
			world.damage_contributors.erase(hull.actor_id)
	elif hulls.has(id):
		# Owner reboarded their own machine.
		_settle_hull(world,hulls[id].actor_id,loss)
	return loss
