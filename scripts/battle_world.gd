class_name WarBattleWorld
extends Node2D

signal visual_effect(id,point,angle,attachment)
var operation
var training
const StrategicSync = preload("res://scripts/network/strategic_replication.gd")
var strategic = null
var network
var is_authority:=true
const FogOfWar = preload("res://scripts/components/fog_of_war.gd")
var fog_of_war: FogOfWar
var radar := preload("res://scripts/components/team_radar.gd").new()
var headless_worker:=false
var sensor_material := ShaderMaterial.new()
var part_debris := preload("res://scripts/components/part_debris.gd").new()
signal match_finished(result)
signal score_changed
signal withdrawn(actor, ready_time: float)
signal combat_event(actor, event, details)
const Actor = preload("res://scripts/combat_actor.gd")
const City = preload("res://scripts/city_map.gd")
const Spatial = preload("res://scripts/spatial_index.gd")
const AI_PER_TICK := 34
const PATHS_PER_TICK := 4
const MAX_PROJECTILES := 2400
var actors: Array[Actor] = []
var player: Actor
var camera_target
var render_rect := Rect2()
var city
var carrier_defense
var ship_loss := preload("res://scripts/components/ship_loss.gd").new()
var engineering = preload("res://scripts/components/field_engineering.gd").new()
var ground_defense
var spatial := Spatial.new()
var projectiles: Array = []
var projectile_pool: Array = []
var effects: Array = []
var effect_pool: Array[Dictionary] = []
var score := [0, 0]
var gauge := [0, 0]
var economy := preload("res://scripts/core/battle_budget.gd").new()
var remaining := 300.0
var elapsed := 0.0
var ended := false
var suspended := false
var pilots := preload("res://scripts/components/pilot_system.gd").new()
var ai_cursor := 0
var ai_decision_budget := 0.0
var ai_enabled := true
var path_budget := PATHS_PER_TICK
var commands: Dictionary = {}
var line_query := PhysicsRayQueryParameters2D.new()
var transport
var spawn_origins: Array[Vector2] = []
var reserved_spawns: Dictionary = {}
var spawn_points: Dictionary = {}
# Non-overlapping timings; the projectile bucket used to include every effect.
var profile_totals := {"ai": 0, "actors": 0, "projectiles": 0, "blade": 0, "propulsion": 0, "environment": 0, "objectives": 0}
var audio_enabled := DisplayServer.get_name() != "headless"
var camera: Camera2D
var audio_pool: Array = []
var audio_cursor := 0
var physics_usec := 0
var peak_physics_usec := 0
var _frame_sample_usec := 0
var _frame_sample_tick := 0
var _frame_sample_totals := {}
var _next_slow_report_usec := 0
var ai_updates := 0
var paths_computed := 0
var match_stats: Dictionary = {}
var damage_contributors: Dictionary = {}
const HQ_POINTS_PER_PERCENT := 50
const HQ_ASSIST_PERCENT := 10
const HQ_DESTROY_BONUS := 1000
var hq_contributions: Dictionary = {}
var hq_rewards_paid: Dictionary = {}
var hq_gauge_fraction := [0.0, 0.0]
var kills := 0
var textures: Dictionary = {}
var projectile_system
var ai
var melee_system
var system_ground_fx
var combat_fx
var environment_fx
var propulsion_fx
var blade_trails
var control_points: Array = []
const Advance = preload("res://scripts/components/breakthrough.gd")
var breakthrough: Advance
var base_threat_until: Dictionary = {}
var objective_clock := 0.0
var engine_clock := 0.0
var supply_idle: Dictionary = {}
var ai_formations: Dictionary = {}

# Managed broad phase is local to this battle. An unregistered body (including
# a newly built obstacle) must never be skipped by a cached sweep.
var motion_space: RefCounted
var _refresh_motion := false

func _init_motion_space() -> void:
	if not is_authority: return
	motion_space = preload("res://scripts/core/battle_backend.gd").create("WarMotionSpace", "--engine-motion")
	if motion_space == null: return
	get_tree().node_added.connect(_motion_scene_change)
	get_tree().node_removed.connect(_motion_scene_change)
	_refresh_motion = true

func _motion_scene_change(node: Node) -> void:
	if motion_space == null or _refresh_motion: return
	if node is PhysicsBody2D or node is CollisionShape2D or node is CollisionPolygon2D:
		_invalidate_motion()

func _invalidate_motion() -> void:
	if motion_space != null:
		motion_space.invalidate()
		_refresh_motion = true

func _bind_motion_space() -> void:
	_refresh_motion = false
	var bodies: Array[WarCombatActor] = []
	if city.global_transform != Transform2D.IDENTITY or global_transform != Transform2D.IDENTITY: return
	for node in get_tree().root.find_children("*","PhysicsBody2D",true,false):
		if node.get_world_2d() != get_world_2d(): continue
		if node is StaticBody2D and node.get_parent() == city and city.buildings.has(node.get_meta("building_id","")):
			continue
		if not node is WarCombatActor or node.get_parent() != self: return
		var shape: CollisionShape2D = node.get_node_or_null("BodyCollision")
		if shape == null or not shape.shape is CircleShape2D or shape.transform != Transform2D.IDENTITY or node.get_shape_owners().size() != 1: return
		if node.motion_mode != CharacterBody2D.MOTION_MODE_FLOATING or node.safe_margin > 1.0 or node.scale != Vector2.ONE or node.rotation != 0.0 or node.skew != 0.0: return
		bodies.append(node)
	motion_space.configure(city.shot_cells,city.grid.region.size.x,city.CELL)
	for body in bodies:
		var circle: CircleShape2D = body.get_node("BodyCollision").shape
		if not circle.changed.is_connected(_invalidate_motion): circle.changed.connect(_invalidate_motion)
		motion_space.register_body(body,circle,body.motor.native_kernel)

func _init_strategic_support():
	if strategic != null: return
	strategic = preload("res://scripts/training/strategic_support.gd").new()
	add_child(strategic)

func _ready() -> void:
	_init_strategic_support()
	sensor_material.shader = preload("res://shaders/sensor_led.gdshader")
	headless_worker = not LobbyClient.worker_ticket.is_empty()
	if headless_worker: visible=false
	elif Session.room.get("fog_of_war",false):
		fog_of_war = FogOfWar.new()
		add_child(fog_of_war)
	if not LobbyClient.battle.is_empty():
		seed(int(LobbyClient.battle.seed))
		is_authority=int(LobbyClient.battle.authority)==LobbyClient.peer_id
	if Session.room.get("submode")=="expedition":operation=preload("res://scripts/components/expedition_rules.gd").new(self)
	if Session.room.get("variant") == "breakthrough" and operation == null and not Session.room.get("training",false):
		if not Session.city.has("sectors"): Session.select_map(Advance.Modes.ADVANCE_MAP)
		breakthrough = Advance.new(Session.city,int(Session.room.get("attacker",0)))
	city = City.new()
	part_debris.z_index = -1
	add_child(part_debris)
	city.z_index = -100
	add_child(city)
	add_child(engineering)
	if Session.city.bases.any(func(base): return base.has("ship")):
		carrier_defense = preload("res://scripts/maps/carrier_defense.gd").new()
		add_child(carrier_defense)
		carrier_defense.setup(self,Session.city.bases)
	if not city.tower_sites.is_empty():
		ground_defense = preload("res://scripts/maps/ground_defense.gd").new()
		add_child(ground_defense)
		ground_defense.setup(self,city.tower_sites)
	city.defense_hit.connect(_defense_hit)
	city.headquarters_hit.connect(_headquarters_hit)
	city.headquarters_destroyed.connect(_headquarters_destroyed)
	city.structure_loss.connect(func(building):
		if building.has("hulls") or (building.headquarters and carrier_defense):
			ship_loss.wreck(self,building)
		else:
			asset_effect("Explosion_Space_1" if Session.city.get("environment","ground")=="space" else "Explosion_Ground_1", building.body.position)
	)
	control_points = Session.city.points.duplicate(true)
	for point in control_points:
		point["owner"] = int(point.owner) if breakthrough != null else -1
		point["capturing"] = -1
		point["progress"] = 1.0 if breakthrough != null else 0.0
		point["radius"] = float(point.get("radius", 180.0)) * 2.0
	city.control_points = control_points
	projectile_system = load("res://scripts/components/projectile_system.gd").new()
	projectile_system.world = self
	add_child(projectile_system)
	projectiles = projectile_system.active
	melee_system = load("res://scripts/components/melee_interactions.gd").new(); melee_system.world = self; add_child(melee_system)
	ai = load("res://scripts/components/battle_ai.gd").new()
	ai.world = self
	add_child(ai)
	blade_trails = load("res://scripts/components/blade_trails.gd").new(); blade_trails.world = self; add_child(blade_trails)
	propulsion_fx = load("res://scripts/components/propulsion_effects.gd").new(); propulsion_fx.world = self; add_child(propulsion_fx)
	system_ground_fx = load("res://scripts/components/combat_effects.gd").new(); system_ground_fx.world = self; system_ground_fx.ground_pass = true; add_child(system_ground_fx)
	combat_fx = load("res://scripts/components/combat_effects.gd").new(); combat_fx.world = self; add_child(combat_fx)
	remaining = float(Session.room.get("duration", 300))
	spawn_origins.clear()
	for team in range(2):
		var base: Dictionary = _origins(team)[0]
		spawn_origins.append(Vector2(base.x,base.y))
	var counts := [int(Session.room.get("team_size", 50)), int(Session.room.get("enemies", 50))]
	if operation!=null:counts[1]=operation.Layout.ENEMIES
	var initial: int = breakthrough.budget() if breakthrough != null else 5000 * maxi(counts[0], counts[1])
	gauge = [initial,initial]
	for team in range(2):
		for index in range(clampi(counts[team], 0, 50)):
			var actor = Actor.new()
			actor.team = team
			actor.actor_id = actors.size()
			actor.spawn_index = index
			actor.is_player = team == int(Session.room.get("player_team", 0)) and index == 0
			var config: Dictionary
			var online_member:Dictionary={}
			if not LobbyClient.battle.is_empty() and (operation==null or team==0):
				var members:Array=LobbyClient.battle.members.filter(func(m):return int(m.team)==team)
				online_member=members[index]
				actor.owner_peer=0 if online_member.get("bot",false) else int(online_member.id)
				actor.network_name=str(online_member.name)
				actor.is_player=actor.owner_peer==LobbyClient.peer_id
			if actor.owner_peer>0:
				config=online_member.formation.filter(func(item):return item.enabled)[0].duplicate(true)
			elif operation!=null and team==1:
				config=Session.default_config(Session.city.enemy_roster[index])
			elif actor.is_player:
				config = Session.formation.filter(func(item): return item.enabled)[0].duplicate(true)
			elif Session.room.get("training",false):
				config = Session.default_config("MS_06F")
			else:
				var roster: Array = ai.make_formation(team, index)
				ai_formations[actor.actor_id] = {"slots": roster, "ready": [0.0, 0.0, 0.0, 0.0], "active": 0}
				config = roster[0]
			actor.config = config
			actor.position = spawn_position(team, index)
			if breakthrough != null and team != breakthrough.attacker and ai_formations.has(actor.actor_id):
				actor.position = ai_respawn_position(actor)
			if operation!=null:
				if team==1:actor.position=city.grid.get_point_position(city.open_cell(operation.enemy_home(index)))
				else:actor.position=deployment_position(team,index,operation.entrance())
			actor.facing = 0 if team == 0 else PI
			actor.path_refresh = float(index % 10) * 0.11
			add_child(actor)
			actor.set_deployment_pending(true)
			actor.fired.connect(_fire)
			actor.destroyed.connect(_destroyed)
			actor.feedback.connect(_feedback)
			actors.append(actor)
			if actor.is_player:
				player = actor
	if player==null:player=actors[0]
	economy.setup(Session.room, actors)
	if DisplayServer.get_name() != "headless" and not headless_worker:
		preload("res://scripts/rendering/battle_art.gd").prepare(self)
	camera = Camera2D.new()
	camera.process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
	camera.zoom = Vector2.ONE * 0.8
	camera.position = player.initial_position
	camera.limit_left = -10000000
	camera.limit_top = -10000000
	camera.limit_right = 10000000
	camera.limit_bottom = 10000000
	add_child(camera)
	if not headless_worker and DisplayServer.get_name() != "headless" and Session.city.id == "ORBITAL_FRONT_3BASE":
		var orbit := preload("res://scripts/maps/orbital_drift.gd").new()
		orbit.name = "OrbitalDrift"
		city.add_child(orbit)
		# Above star pages, below solid props, projectiles and actors.
		city.move_child(orbit, city.coverage.get_index() + 1 + Session.city.terrainChunks.size())
		orbit.setup(self, Session.city)
	if not headless_worker: add_child(preload("res://scripts/maps/outside_backdrop.gd").new())
	var listener := AudioListener2D.new()
	camera.add_child(listener)
	listener.make_current()
	spatial.rebuild(actors)
	_init_motion_space()
	environment_fx = load("res://scripts/components/environment_effects.gd").new(); environment_fx.world = self; add_child(environment_fx)
	var shadows = preload("res://scripts/components/unit_shadows.gd").new(); shadows.world = self; add_child(shadows)
	MapCache.world = self; MapCache.refresh()
	city.building_destroyed.connect(func(_position): MapCache.refresh_terrain())
	transport = load("res://scripts/network/local_battle_transport.gd").new(); transport.name = "LocalAuthorityTransport"; transport.authority = self; add_child(transport)
	transport.command_received.connect(_accept_command)
	match_finished.connect(_task_result)
	if not LobbyClient.battle.is_empty():
		network=preload("res://scripts/network/online_battle.gd").new();network.world=self;add_child(network)

# Active transports are owned by the simulation. Copy the target at launch so
# capture, HQ destruction and replacement of snapshot dictionaries cannot reroute it.
const REINFORCEMENT_SECONDS := 5.0
var reinforcements: Dictionary = {}
signal reinforcement_arrived(route: Dictionary)

func _origins(team: int) -> Array:
	if breakthrough != null and team == breakthrough.attacker:
		return control_points.filter(func(point): return int(point.sector) < 0)
	return Session.city.bases.filter(func(base): return int(base.owner) == team)

func deployment_roster(slots: Array, team: int, submitted := false) -> Dictionary:
	var roster := Session.deployment_roster(slots, Session.room, team, submitted)
	if breakthrough == null: return roster
	for entry in roster.entries:
		entry.repair_seconds = ceili(repair_delay(team,entry.cost))
		if not entry.allowed or int(entry.cost) <= breakthrough.cost_limit(): continue
		entry.reasons.append("stage")
		entry.stage_limit = breakthrough.cost_limit()
		entry.allowed = false
		if int(entry.index) < slots.size(): roster.active_cost -= entry.cost
		roster.available.erase(entry)
	return roster

func recall_bases(team: int) -> Array:
	return Session.city.bases.filter(func(base): return int(base.owner) == team and city.base_alive(base))

func deployment_choices(team: int) -> Array:
	if operation!=null and team==0:return operation.choices()
	var choices := recall_bases(team)
	if choices.is_empty() and (breakthrough == null or team != breakthrough.attacker): return []
	for point in control_points:
		if breakthrough != null and not breakthrough.deployable(point,team): continue
		if int(point.owner) == team: choices.append(point)
	return choices

func reinforcement_route(team: int, point: Dictionary) -> Dictionary:
	if operation != null or point.is_empty() or int(point.get("owner",-1)) != team: return {}
	var target := Vector2(point.x,point.y)
	var origin := Vector2.ZERO
	var distance := INF
	var source_id := ""
	for base in _origins(team):
		if str(base.id) == str(point.id): return {}
		if not base.has("sector") and not city.base_alive(base): continue
		var candidate := Vector2(base.x,base.y)
		var length := candidate.distance_to(target)
		if length < distance:
			distance = length
			origin = candidate
			source_id = str(base.id)
	if not is_finite(distance): return {}
	return {"source":source_id,"origin":origin,"target":target,"duration":REINFORCEMENT_SECONDS,"id":str(point.id),"radius":float(point.get("radius",360))}

func launch_reinforcement(actor: WarCombatActor, point: Dictionary, slot: int) -> bool:
	if reinforcements.has(actor.actor_id): return true
	var route := reinforcement_route(actor.team,point)
	if route.is_empty(): return false
	route.slot = slot
	route.start = elapsed
	reinforcements[actor.actor_id] = route
	return true

func _step_reinforcements() -> void:
	if reinforcements.is_empty(): return
	for id in reinforcements.keys():
		var route: Dictionary = reinforcements[id]
		if elapsed < route.start + route.duration: continue
		reinforcements.erase(id)
		var actor: WarCombatActor = actors[id]
		var landing := reinforcement_landing(actor.spawn_index,route)
		if actor.owner_peer > 0 and network != null:
			network.complete_spawn(actor,int(route.slot),landing)
		elif actor == player:
			reinforcement_arrived.emit(route)
		elif ai_formations.has(id):
			_respawn_ai(actor,int(route.slot),landing)

func reinforcement_landing(serial: int, route: Dictionary) -> Vector2:
	var target: Vector2 = route.target
	var toward: Vector2 = target.direction_to(route.origin)
	if toward == Vector2.ZERO: toward = Vector2.LEFT
	var radius: float = route.radius
	var lateral := float((serial+3)%7-3)*66.0
	# Measure from the objective centre, allowing half a grid diagonal for snapping.
	var distance := 2.0 * (radius + 96.0)
	var tolerance: float = city.grid.cell_size.length() * 0.5
	for depth in [0,96,192,320,512]:
		for shift in [0,96,-96,192,-192,320,-320,480,-480]:
			var candidate: Vector2i = city.cell_for(target + toward*(distance+depth) + toward.orthogonal()*(lateral+shift))
			if city.grid.is_point_solid(candidate): continue
			var pos: Vector2 = city.grid.get_point_position(candidate)
			if (pos-target).dot(toward) >= distance-tolerance: return pos
	# Very short approaches or tight terrain may not fit the full offset.
	var fallback: Vector2i = city.open_cell(target + toward*distance + toward.orthogonal()*lateral)
	var landing: Vector2 = city.grid.get_point_position(fallback)
	if not city.grid.is_point_solid(fallback) and (landing-target).dot(toward) > radius: return landing
	return city.open_position(route.origin)

func deployment_position(team: int, serial: int, point: Dictionary) -> Vector2:
	var bases: Array = _origins(team)
	for index in range(bases.size()):
		if str(bases[index].id) == str(point.id): return spawn_position(team, serial, index)
	var route := reinforcement_route(team,point)
	if not route.is_empty(): return reinforcement_landing(serial,route)
	var origin := Vector2(point.x, point.y)
	var offset := Vector2.from_angle(serial * 2.399963) * (55.0 + (serial % 3) * 35.0)
	return city.grid.get_point_position(city.open_cell(origin + offset))

func ai_respawn_position(actor: WarCombatActor) -> Vector2:
	var point := _ai_respawn_point(actor)
	return actor.position if point.is_empty() else deployment_position(actor.team,actor.spawn_index,point)

func _ai_respawn_point(actor: WarCombatActor) -> Dictionary:
	var all_choices := deployment_choices(actor.team)
	if all_choices.is_empty(): return {}
	if breakthrough != null:
		var best := -2
		for point in all_choices: best = maxi(best, int(point.get("sector",-2)))
		var forward := all_choices.filter(func(point): return int(point.get("sector",-2)) == best)
		return forward[actor.spawn_index % forward.size()]
	var defend_base: bool = elapsed < float(base_threat_until.get(actor.team,0))
	if defend_base: all_choices = all_choices.filter(func(point): return point in Session.city.bases)
	if all_choices.is_empty(): return {}
	var threatened: Dictionary = {}
	var pressure := 0
	for point in all_choices:
		var count := 0
		var pos := Vector2(point.x, point.y)
		for enemy in actors:
			if enemy.hp>0 and enemy.team!=actor.team and enemy.position.distance_squared_to(pos)<900.0*900.0: count+=1
		if count>pressure: pressure=count;threatened=point
	if not threatened.is_empty(): return threatened
	if defend_base: return all_choices[actor.spawn_index % all_choices.size()]
	for point in control_points:
		if int(point.get("last_owner",-1))!=actor.team or elapsed-float(point.get("lost_at",-100))>30: continue
		var destination:=Vector2(point.x,point.y)
		var nearest:Dictionary=all_choices[0]
		for choice in all_choices:
			if Vector2(choice.x,choice.y).distance_squared_to(destination)<Vector2(nearest.x,nearest.y).distance_squared_to(destination):nearest=choice
		return nearest
	var choices: Array = control_points.filter(func(point): return int(point.owner) == actor.team)
	if choices.is_empty(): choices=all_choices
	return choices[randi_range(0, choices.size()-1)]

func _respawn_ai(actor: WarCombatActor, slot: int, landing: Vector2) -> void:
	var formation: Dictionary = ai_formations[actor.actor_id]
	formation.active = slot
	actor.position = landing
	# Even an identical loadout starts a new life. A late death event
	# from the previous sortie must not kill the replica again.
	if network != null: network.owners.spawned(actor)
	actor.configure(formation.slots[slot])
	actor.reset_physics_interpolation()
	actor.entry_remaining = actor.Entry.DROP + actor.Entry.SETTLE
	actor.path = PackedVector2Array(); actor.path_refresh = 0
	ai.memory.erase(actor.actor_id)

func spawn_position(team: int, index: int, selected_base: int = -1) -> Vector2:
	var key := team * 10000 + (selected_base + 1) * 100 + index
	if spawn_points.has(key):
		return spawn_points[key]
	var bases: Array = _origins(team)
	var ordinal := maxi(0, index)
	var base: Dictionary = bases[(ordinal % bases.size()) if selected_base < 0 else clampi(selected_base, 0, bases.size()-1)]
	var rank := ordinal / bases.size()
	# Keep the two opening lines equally far from their objective, clear of the longer bow.
	var approach := 280.0 * float(Session.city.get("battleScale", 1.0))
	if base.has("ship"):
		for ship in Session.city.bases:
			approach = maxf(approach, float(ship.get("height",0))*0.5 + 100.0)
	var offset := Vector2(approach if team == 0 else -approach, (rank % 7) * 90 - 270)
	offset.x += (rank / 7) * (90 if team == 0 else -90)
	var cell: Vector2i = city.open_cell(Vector2(base.x, base.y) + offset)
	if reserved_spawns.has(cell):
		var found := false
		for radius in range(1, 20):
			for x in range(-radius, radius + 1):
				for y in range(-radius, radius + 1):
					var candidate := cell + Vector2i(x, y)
					if city.grid.is_in_boundsv(candidate) and not city.grid.is_point_solid(candidate) and not reserved_spawns.has(candidate):
						cell = candidate
						found = true
						break
				if found:
					break
			if found:
				break
	reserved_spawns[cell] = true
	spawn_points[key] = city.grid.get_point_position(cell)
	return spawn_points[key]

func submit_command(actor_id: int, command: Dictionary) -> void:
	if network!=null:network.command(command)
	else:transport.submit_command(actor_id, command)

func submit_ai_command(actor_id: int, command: Dictionary) -> void:
	transport.submit_ai_command(actor_id, command)

func _accept_command(actor_id: int, _sequence: int, command: Dictionary) -> void:
	if actor_id < 0 or actor_id >= actors.size() or ended:
		return
	# All human/AI controllers submit intentions. Only this world changes combat state.
	commands[actor_id] = command.duplicate()

func _recall_base(team: int, destination: String) -> Dictionary:
	for base in recall_bases(team):
		if str(base.id) == destination: return base
	return {}

func _begin_emergency_return(actor: WarCombatActor, destination: String) -> bool:
	if not is_authority or ended or reinforcements.has(actor.actor_id): return false
	if destination == economy.RETURN_TO_BASE:
		if not economy.accounts.has(actor.actor_id): return false
	elif _recall_base(actor.team, destination).is_empty(): return false
	return actor.begin_emergency_return(destination)

func facility_interaction(actor: WarCombatActor) -> String:
	if ended or actor.cargo != null or actor.on_foot() or not actor.can_emergency_return(): return ""
	if actor.abilities.evasion > 0 or actor.visual.attack_clip == "EnterPilot": return ""
	if strategic != null and strategic.nearby(actor) != null: return ""
	if operation != null:
		var state: Dictionary = operation.state
		if state.done.size() == 4 and operation.near(actor,"exit"): return ""
		if not "cargo" in state.done:
			if state.carrier == actor.actor_id and operation.near(actor,"delivery"): return ""
			if state.carrier == -1 and operation.near(actor,"cargo"): return ""
	var beacon:String = engineering.sfs.nearest(actor)
	var depot:String = engineering.nearest_depot(actor)
	if beacon.is_empty(): return depot
	if not depot.is_empty() and not engineering.sfs.calls.has(beacon):
		var d := actor.position.distance_squared_to(engineering.all_sites[depot].body.position)
		if d < actor.position.distance_squared_to(engineering.sites[beacon].body.position): return depot
	return beacon

func depot_interaction(actor: WarCombatActor) -> String:
	var id := facility_interaction(actor)
	return id if not id.is_empty() and engineering.all_sites[id].kind == "depot" else ""

func interact(actor: WarCombatActor) -> void:
	if not is_authority or actor.emergency_return_remaining >= 0 or actor.cargo != null: return
	if not actor.sfs_unit.is_empty():
		engineering.sfs.dismount(actor)
		return
	if projectile_system.modules.fields.pickup_ammo(actor): return
	var station := facility_interaction(actor)
	if not station.is_empty() and engineering.all_sites[station].kind == "sfs":
		engineering.sfs.request(actor,station)
	elif not station.is_empty():
		actor.begin_emergency_return(actor.REPAIR_PREFIX + station)
	elif operation != null:
		operation.interact(actor)

func repair_deadline(actor: WarCombatActor, withdrawal := false) -> float:
	if operation != null and not withdrawal: return 1e12
	return elapsed + repair_delay(actor.team,pilots.sortie_cost(actor))

func repair_delay(team: int, cost: int) -> float:
	var rate := Advance.Modes.DEFENDER_REPAIR if breakthrough != null and team != breakthrough.attacker else 1.0
	return cost * rate / 5.0

func _finish_emergency_return(actor: WarCombatActor) -> bool:
	if not is_authority or ended or actor.hp <= 0 or actor.awaiting_deployment or actor.emergency_return_remaining != 0.0: return false
	var destination := actor.emergency_return_destination
	if actor.repairing_at_depot():
		actor.cancel_emergency_return()
		if not engineering.depot_available(actor,destination.trim_prefix(actor.REPAIR_PREFIX)): return false
		actor.parts.reset(actor)
		actor.shield_hp = actor.attributes.shield
		actor.visual.shield_visible = actor.shield_hp > 0
		actor.visual.last_flags = -1
		return true
	actor.cancel_emergency_return()
	if destination == economy.RETURN_TO_BASE:
		if not economy.recall(actor.actor_id): return false
		var deadline := repair_deadline(actor,true)
		if network != null: network.record_repair(actor,deadline)
		withdrawn.emit(actor,deadline)
		pilots.clear_sortie(self,actor)
		damage_contributors.erase(actor.actor_id)
		actor.set_deployment_pending(true)
		return true
	var base := _recall_base(actor.team, destination)
	if base.is_empty(): return false
	_land_emergency_return(actor, deployment_position(actor.team, actor.spawn_index, base))
	return true

func _land_emergency_return(actor: WarCombatActor, landing: Vector2) -> void:
	actor.position = landing
	actor.set_deployment_pending(false)
	actor.entry_remaining = actor.Entry.DROP + actor.Entry.SETTLE
	actor.invulnerable = maxf(actor.invulnerable, actor.entry_remaining + 3.0)
	actor.emergency_return_remaining = -1.0; actor.emergency_return_ready = false
	actor.velocity = Vector2.ZERO; actor.knockback = Vector2.ZERO
	actor.order_move = Vector2.ZERO; actor.order_fire = false; actor.order_secondary = false; actor.order_boost = false
	actor.visual.attack_clip = ""; actor.visual.pose_valid = false
	city.allow_roof_exit(actor)
	actor.reset_physics_interpolation()
	if actor == player:
		camera.position = landing
		camera.reset_smoothing()

func _apply_command(actor: WarCombatActor, command: Dictionary) -> void:
	if actor.exit_remaining > 0 or actor.parked_by >= 0 or actor.visual.attack_clip == "EnterPilot": return
	if strategic != null and (actor.cargo != null or command.get("interact",false)): command = strategic.handle(actor,command)
	if is_authority and command.has("pilot") and pilots.transfer(self, actor, command.pilot == "board", command.get("board_target",-1)): return
	if command.has("return_destination"):
		_begin_emergency_return(actor, str(command.return_destination))
		return
	if command.get("interact",false): interact(actor)
	if actor.awaiting_deployment: return
	if actor.emergency_return_remaining >= 0 and (Vector2(command.get("move", Vector2.ZERO)).length_squared() > 0.0001 or command.get("fire", false) or command.get("secondary", false) or command.get("boost", false) or command.get("tackle", false)):
		actor.cancel_emergency_return()
	if actor.emergency_return_remaining >= 0:
		actor.order_move = Vector2.ZERO; actor.order_aim = Vector2.from_angle(actor.emergency_return_facing)
		actor.order_target = actor.position + actor.order_aim * 1000.0
		actor.order_fire = false; actor.order_secondary = false; actor.order_boost = false
		actor.order_guard = false; actor.order_tackle = false
		return
	if actor.arsenal.action_locked() or actor.tackle_remaining > 0:
		actor.order_move = Vector2.ZERO; actor.order_boost = false; actor.order_guard = false
		actor.order_secondary = false; actor.order_system = false; actor.order_boost_system = false; actor.order_flight = false; actor.order_transform = false
		actor.order_fire = command.get("fire", false) if not actor.clash.is_empty() and actor.tackle_remaining <= 0 else false
		return
	actor.read_steering(command)
	if actor.relief != null:
		actor.aim_altitude = INF
		var aim_id := int(command.get("aim_actor",-1))
		if aim_id >= 0 and aim_id < actors.size():
			var target = actors[aim_id]
			if target.hp > 0 and not target.awaiting_deployment and target.team != actor.team:
				actor.aim_altitude = actor.relief.HIGH_AIR if target.UnitEnvironment.airborne(target) else actor.relief.ground(target.position)
	if command.has("build_kind"): engineering.place(actor,command.build_kind,command.get("build_point"))
	actor.read_actions(command)
	if command.get("evade",false) == true: actor.abilities.try_evade()
	if actor.order_tackle and melee_system.try_tackle(actor): return
	if actor.order_move.length_squared() > 0.0001 or actor.order_fire or actor.order_secondary or actor.order_boost:
		supply_idle[actor.actor_id] = 0.0; actor.supplying = false; actor.arsenal.supply_elapsed = 0.0
	if command.has("slot"):
		var selected := clampi(int(command.slot), 0, actor.weapon_ids.size() - 1)
		if selected != actor.slot and (network==null or actor.model.main_slots.any(func(slot):return int(slot)==selected)): actor.switch_weapon(selected)
	if command.has("artillery_slot"): actor.arsenal.request_artillery(int(command.artillery_slot), actor.order_target)
	if command.has("secondary_slot"): actor.arsenal.select_secondary(int(command.secondary_slot))
	elif command.get("cycle_secondary", false): actor.arsenal.cycle_secondary()
	if command.get("reload", false):
		if command.get("reload_secondary", false):
			if actor.secondary_slot >= 0: actor.arsenal.reload_weapon(actor.secondary_slot)
		else: actor.arsenal.reload_weapon(actor.slot)

# The loading screen warms the frozen roster in small slices. Direct-entry
# tools and late joins may defer the rest to the initial selection / arrival.
const WARM_CLIPS := ["OnMovingWalk", "OnMoving", "Common_Shoot_A", "Common_Idle"]
var _warm_actor := 0
var _warm_clip := 0

# Progress is measured by completed actor/clip pairs. Do not tick the world,
# consume combat RNG, play feedback or move any actor during this pass.
func prepare_deployment(budget_usec: int = 4000) -> float:
	if actors.is_empty() or headless_worker or _warm_clip > WARM_CLIPS.size(): return 1.0
	_warm_poses(budget_usec)
	return float(_warm_clip * actors.size() + _warm_actor) / ((WARM_CLIPS.size() + 1) * actors.size())

func _warm_poses(budget_usec: int = 450) -> void:
	if _warm_actor >= actors.size(): _warm_actor = 0
	var deadline := Time.get_ticks_usec() + budget_usec
	if _warm_clip == 0: projectile_system.warm_shots(actors.size(), deadline)
	while _warm_clip <= WARM_CLIPS.size() and not actors.is_empty():
		var visual := actors[_warm_actor].visual
		if visual != null:
			if _warm_clip == WARM_CLIPS.size():
				if not visual.warm_loadout(deadline): break
			elif not visual.warm_clip(WARM_CLIPS[_warm_clip], deadline): break
		_warm_actor += 1
		if _warm_actor >= actors.size():
			_warm_actor = 0
			_warm_clip += 1
		if Time.get_ticks_usec() >= deadline: break

# Simulation, fire, pose clocks, hit tests and the client's interpolation
# always run on their original clocks. Only coalesce visual submissions when
# multiple physics ticks run before one draw. Limit the trail sample gap to
# three ticks (50 ms) even during a long render stall.
var _presentation_delta := 0.0
var _trail_delta := 0.0
var presented_count := 0

func _submit_trails() -> void:
	var started := Time.get_ticks_usec()
	blade_trails.step(_trail_delta)
	_trail_delta = 0.0
	profile_totals.blade += Time.get_ticks_usec() - started

func _submit_effects() -> void:
	var delta := _presentation_delta
	_presentation_delta = 0.0
	var next := Time.get_ticks_usec()
	propulsion_fx.step(delta)
	var started := Time.get_ticks_usec()
	profile_totals.propulsion += started - next
	environment_fx.step(delta)
	var viewer = camera_target if is_instance_valid(camera_target) and camera_target.hp > 0 else player
	for actor: WarCombatActor in actors:
		if actor.presentation_active and (actor.relief != null or actor.silhouette or actor.elevation < 1.0 or actor.water_shader_depth != 0):
			actor.UnitEnvironment.present(actor,viewer)
	profile_totals.environment += Time.get_ticks_usec() - started

# One render budget for the whole visible roster. Advance the pose scheduler
# once per draw even when Godot catches up eight simulation steps. Only very
# distant, low-priority rigs use this clock. Their animation uses actual time.
var pose_phase := 0
var _last_draw_tick := -1
var dense_presentation := not OS.get_cmdline_user_args().has("--classic-crowd")

func advance_pose_phase(tick: int) -> void:
	if _last_draw_tick < 0 or presented_count < 96 or not dense_presentation:
		pose_phase = tick
	else:
		pose_phase += clampi(tick - _last_draw_tick, 0, 3)
	_last_draw_tick = tick

func _process(delta:float) -> void:
	advance_pose_phase(Engine.get_physics_frames())
	if _trail_delta > 0.0: _submit_trails()
	if _presentation_delta > 0.0: _submit_effects()
	if ended: return
	if not headless_worker and elapsed < 2.5 and _warm_clip <= WARM_CLIPS.size() and is_physics_processing():
		_warm_poses()
	if network!=null and not is_authority:network.present(minf(delta,0.1))
	if OS.has_feature("editor") and is_authority and not headless_worker:
		if Session.settings.performanceStats and not suspended:
			_sample_editor_frame()
		else:
			_frame_sample_usec = 0

# Include all catch-up physics steps between render frames. Wall time also
# includes drawing and editor stalls, so report it separately from simulation.
func _sample_editor_frame() -> void:
	var now := Time.get_ticks_usec()
	if now < _next_slow_report_usec: return
	var tick := Engine.get_physics_frames()
	var elapsed_usec := now - _frame_sample_usec
	var target_fps := Engine.max_fps if Engine.max_fps > 0 else 60
	if _frame_sample_usec > 0 and elapsed_usec > 1_250_000.0 / target_fps:
		var section_ms := {}
		for key in profile_totals:
			section_ms[key] = (profile_totals[key] - _frame_sample_totals[key]) / 1000.0
		print("[Battle slow frame] %.2f ms, ticks=%d units=%d shots=%d sections_ms=%s" % [
			elapsed_usec / 1000.0, tick - _frame_sample_tick, actors.size(), projectiles.size(), section_ms])
		_next_slow_report_usec = now + 2_000_000
		_frame_sample_usec = 0
		return
	_frame_sample_usec = now
	_frame_sample_tick = tick
	for key in profile_totals:
		_frame_sample_totals[key] = profile_totals[key]

func _physics_process(delta: float) -> void:
	if fog_of_war != null and not ended: fog_of_war.refresh(self,delta)
	if is_authority and not suspended and not ship_loss.wrecks.is_empty(): ship_loss.tick(self,delta)
	if carrier_defense and not suspended and not ended: carrier_defense.tick(delta)
	if ground_defense and not suspended and not ended: ground_defense.tick(delta)
	# Movement loops are local to the listener, including on a non-host peer.
	if not headless_worker and not ended and not suspended:
		engine_clock += delta
		if engine_clock >= 0.05:
			GameAudio.update_engines(actors, player.position)
			engine_clock = fmod(engine_clock, 0.05)
	if not is_authority:
		if network!=null and network.owners.initialized and network.phase=="playing" and not suspended and not ended and player.hp>0:
			if commands.has(player.actor_id):
				_apply_command(player,commands[player.actor_id]);commands.erase(player.actor_id)
			if player.cargo != null: player.cargo.predict_input(delta)
			if engineering.equipped(player) or player.tool_motion >= 0: engineering.step_actor(player,delta)
			player.tick(delta)
			if breakthrough != null: breakthrough.limit_movement(player)
			melee_system.step_client(delta)
		return
	if suspended or ended:
		return
	var started := Time.get_ticks_usec()
	elapsed += delta
	_step_reinforcements()
	remaining = maxf(0, remaining - delta)
	spatial.rebuild(actors,ai_enabled)
	path_budget = PATHS_PER_TICK
	if ai_enabled: ai.prepare()
	# Reduce decision frequency by 10%; preserve simulation and weapon ticks.
	ai_decision_budget += float(mini(AI_PER_TICK, maxi(1, ceili(actors.size() / 4.0)))) * 0.8
	var decisions := floori(ai_decision_budget)
	ai_decision_budget -= decisions
	for unused in range(decisions):
		var actor = actors[ai_cursor % actors.size()]
		ai_cursor += 1
		if ai_enabled and actor.parked_by < 0 and not actor.is_player and actor.owner_peer==0 and actor.hp > 0:
			_think(actor)
	spatial.finish_decisions()
	profile_totals.ai += Time.get_ticks_usec() - started
	var actor_started := Time.get_ticks_usec()
	render_rect = Rect2(camera.position + camera.offset - get_viewport_rect().size / camera.zoom / 2, get_viewport_rect().size / camera.zoom)
	var visible_rect := unit_render_rect()
	presented_count = 0
	if _refresh_motion: _bind_motion_space()
	if motion_space != null: motion_space.begin_step()
	for actor: WarCombatActor in actors:
		if actor.begin_world_step(delta, visible_rect, not headless_worker): presented_count += 1
		if not commands.is_empty():
			var id := actor.actor_id
			var command: Variant = commands.get(id)
			if command != null:
				_apply_command(actor, command)
				commands.erase(id)
		if engineering.equipped(actor) or actor.tool_motion >= 0 or engineering.jobs.has(actor.actor_id):
			engineering.step_actor(actor,delta,network!=null and network.owners.remote(actor))
		if network!=null and not actor.awaiting_deployment and network.owners.remote(actor) and actor.hp>0 and actor.entry_remaining<=0 and actor.emergency_return_remaining<0:
			network.owners.step_remote(actor,delta)
		else:actor.tick(delta)
		if breakthrough != null: breakthrough.limit_movement(actor)
		if operation==null and not actor.is_player and ai_formations.has(actor.actor_id) and actor.hp <= 0 and actor.respawn_remaining <= 0 and not reinforcements.has(actor.actor_id) and not economy.accounts.has(actor.actor_id):
			var formation: Dictionary = ai_formations[actor.actor_id]
			for offset in range(1, 5):
				var next := (int(formation.active) + offset) % 4
				if formation.slots[next].is_empty() or float(formation.ready[next]) > elapsed: continue
				if breakthrough != null and not breakthrough.permits(formation.slots[next]): continue
				var destination := _ai_respawn_point(actor)
				if destination.is_empty(): break
				if not launch_reinforcement(actor,destination,next):
					_respawn_ai(actor,next,deployment_position(actor.team,actor.spawn_index,destination))
				break
		spatial.relocate(actor.actor_id)
	if motion_space != null: motion_space.end_step()
	engineering.sfs.step()
	camera.position = camera_target.position if is_instance_valid(camera_target) and camera_target.hp > 0 else player.position
	profile_totals.actors += Time.get_ticks_usec() - actor_started
	var projectile_started := Time.get_ticks_usec()
	melee_system.step(delta)
	projectile_system.step(delta)
	if strategic != null: strategic.step(delta)
	var mark := Time.get_ticks_usec()
	profile_totals.projectiles += mark - projectile_started
	if not headless_worker:
		_trail_delta += delta
		_presentation_delta += delta
		var immediate := actors.size() < 48 or not is_processing()
		if immediate or _trail_delta >= (0.05 if presented_count >= 64 else 1.0/30.0):
			_submit_trails()
		if immediate or _presentation_delta >= 1.0/30.0:
			_submit_effects()
		mark = Time.get_ticks_usec()
	objective_clock += delta
	if objective_clock >= 0.1:
		_step_objectives(objective_clock)
		objective_clock = 0
	profile_totals.objectives += Time.get_ticks_usec() - mark
	advance_lifetimes(effects, delta, effect_pool)
	if operation==null and remaining <= 0:
		finish_match()
	physics_usec = Time.get_ticks_usec() - started
	peak_physics_usec = maxi(peak_physics_usec, physics_usec)

# Preserve draw order while retiring a burst of trails/impacts in a single pass.
static func advance_lifetimes(items: Array, delta: float, pool = null) -> void:
	var kept := 0
	for i in items.size():
		var item: Dictionary = items[i]
		var life := float(item.life) - delta
		if life <= 0:
			if pool != null and item.has("asset") and pool.size() < 256:
				item.attachment = null
				pool.append(item)
			continue
		item.life = life
		if i != kept: items[kept] = item
		kept += 1
	if kept < items.size(): items.resize(kept)

func _think(actor) -> void:
	if actor.awaiting_deployment or operation!=null and actor.team==0:return
	ai.think(actor)

func line_clear(from: Vector2, to: Vector2) -> bool:
	if projectile_system != null and projectile_system.probe_sight and projectile_system.native_query.clear_corridor(from,to):
		return true
	line_query.from = from; line_query.to = to; line_query.collision_mask = 1
	return get_world_2d().direct_space_state.intersect_ray(line_query).is_empty()

const Welder = preload("res://scripts/components/pilot_welder.gd")
func _fire(actor, origin: Vector2, direction: Vector2, weapon_data: Dictionary) -> void:
	if ended or actor.hp <= 0: return
	if weapon_data.get("symmetricWrist",false): actor.visual.show_wrist_fire(int(weapon_data.get("wrist_barrel",0)))
	if weapon_data.get("id") == Welder.ID:
		if network != null and not is_authority:
			if not network.owners.local(actor): return
			network.owners.queue(["weld"])
		Welder.pulse(self,actor)
		return
	if network!=null and not is_authority:
		if network.owners.local(actor):network.owners.shot(actor,origin,direction,weapon_data)
		return
	if network!=null:network.shot_effect_owner=actor.owner_peer
	projectile_system.fire(actor, origin, direction, weapon_data)
	if network!=null:network.shot_effect_owner=0
	if network!=null:
		var details := {"sound":weapon_data.get("sound","")}
		if weapon_data.has("irradiation"):
			details.irradiation = int(weapon_data.runtime_slot)
			details.bearing = direction.angle()
		if weapon_data.get("symmetricWrist",false): details.wrist = int(weapon_data.get("wrist_barrel",0))
		combat_event.emit(actor,"networkShot",details)

func _effect(point: Vector2, color: Color, radius: float) -> void:
	if effects.size() < 128:
		effects.append({"position": point, "color": color, "radius": radius, "life": 0.3})

func _task_event(source, metric: String, target = null, weapon: String = "", amount: int = 1, building: String = "") -> void:
	if Session.room.get("training",false) or not is_instance_valid(source): return
	if network == null:
		if source != player: return
	elif source.owner_peer <= 0: return
	# Capture unit and kit cost before either actor can redeploy. Only the owner
	# evaluates this event against their accepted tasks and writes their profile.
	var event := ["task", source.owner_peer, source.config.unit, int(source.model.cost), metric,
		target.config.unit if is_instance_valid(target) else "", int(target.model.cost) if is_instance_valid(target) else 0,
		weapon, amount, building]
	if network == null or source.owner_peer == LobbyClient.peer_id:
		apply_task_event(event)
	elif is_authority:
		network.events.append(event)

func apply_task_event(event: Array) -> void:
	var tags: Array = Catalog.index.get(event[2],{}).get("tags",[])
	var faction := ""
	var era := ""
	for tag in tags:
		if str(tag) in ["EFSF","ZEON","AEUG","OMNI","ZAFT"]: faction = str(tag)
		elif str(tag).begins_with("0079") or str(tag).begins_with("UC"): era = str(tag)
	var path := preload("res://scripts/core/battle_modes.gd").from_room(Session.room)
	Session.record_task_event({
		"kind":"match" if event[4] in ["complete","win","capture"] else "kill",
		"player_unit":event[2], "player_cost":event[3], "metric":event[4],
		"target_unit":event[5], "target_cost":event[6], "weapon":event[7], "amount":event[8], "building":event[9],
		"mode":path[0], "secondary_mode":path[1], "submode":path[2],
		"matchup":Session.room.get("submode","order") if path[0]=="skirmish" else "", "faction":faction, "era":era})

func _task_result(result: Dictionary) -> void:
	if headless_worker or not is_instance_valid(player): return
	_task_event(player,"complete")
	if int(result.winner) == player.team: _task_event(player,"win")

func _destroyed(actor, _attacker) -> void:
	if not is_authority:return
	if ended:
		return
	var loss := pilots.on_death(self,actor)
	if loss.is_empty():
		damage_contributors.erase(actor.actor_id)
		return
	var target = loss.target
	var cost := int(loss.cost)
	if ai_formations.has(actor.actor_id):
		var formation: Dictionary = ai_formations[actor.actor_id]
		formation.ready[int(formation.active)] = elapsed + repair_delay(actor.team,cost)
	if operation!=null and actor.parked_by < 0:operation.died(actor)
	if actor.parked_by < 0: stats_for(actor).deaths += 1
	if is_instance_valid(_attacker) and _attacker != actor and _attacker.team == actor.team:
		_award_score(_attacker,"friendlyLoss",-0.5*cost,{"name":target.model.unit.name})
	if is_instance_valid(_attacker) and _attacker.team != actor.team:
		stats_for(_attacker).kills += 1
		_award_score(_attacker, "killScore", cost * economy.KILL_MULTIPLIER, {"name": target.model.unit.name})
		if _attacker == player or _attacker.owner_peer > 0:
			var weapons: Array = _attacker.model.get("weapons",[])
			var weapon_category := str(actor.defeat_weapon.get("category",""))
			if weapon_category.is_empty() and _attacker.slot >= 0 and _attacker.slot < weapons.size(): weapon_category = str(weapons[_attacker.slot].get("category",""))
			_task_event(_attacker,"kills",target,weapon_category)
	for id in damage_contributors.get(actor.actor_id, {}):
		if id < 0 or id >= actors.size() or actors[id] == _attacker or actors[id].team == actor.team: continue
		stats_for(actors[id]).assists += 1
		_award_score(actors[id], "assistScore", cost, {"victim": actor.actor_id})
		_task_event(actors[id],"kills_assists",target,str(damage_contributors[actor.actor_id][id]))
	damage_contributors.erase(actor.actor_id)
	score[1 - actor.team] += 1
	if loss.debit and (breakthrough == null or int(loss.team) == breakthrough.attacker): gauge[loss.team] = maxi(0, gauge[loss.team] - cost)
	kills += 1
	GameAudio.play_at(Catalog.audio.get("death"), actor.position, player.position, "Sfx", 1.0, actor == player)
	if _attacker == player and player.team != actor.team: GameAudio.play_at(Catalog.audio.get("kill"), player.position, player.position, "Sfx", 1.0, true)
	score_changed.emit()
	if operation==null and gauge[loss.team] <= 0:
		finish_match()

func finish_match() -> void:
	if Session.room.get("training",false):return
	if ended:
		return
	ended = true
	var participants := actors.filter(func(a): return a.parked_by < 0)
	var result := {"score": score.duplicate(), "elapsed": elapsed,
		"gauge": gauge.duplicate(), "winner": -1 if gauge[0] == gauge[1] else (0 if gauge[0] > gauge[1] else 1),
		"participants": participants.size(), "initial_gauge": 5000 * maxi(int(Session.room.get("team_size", 1)), int(Session.room.get("enemies", 1))), "rows": participants.map(func(a): return stats_for(a).duplicate(true))}
	if breakthrough != null:
		result.winner = breakthrough.attacker if breakthrough.won else 1 - breakthrough.attacker
		result.initial_gauge = breakthrough.budget()
		result.attacker = breakthrough.attacker
		result.stage = breakthrough.stage
	if operation!=null:
		result.winner=0 if operation.state.won else 1
		result.mission={"completed":operation.state.done.size(),"evacuated":operation.state.evacuated.size(),"players":participants.filter(func(a):return a.team==0).size()}
	result.budgets = economy.settle(int(result.winner), actors, elapsed)
	Session.last_result = result
	Session.room.ready = false
	match_finished.emit(result)

func texture(path: String) -> Texture2D:
	if not textures.has(path):
		textures[path] = load(path)
	return textures[path]

func asset_effect(id: String, point: Vector2, angle: float = 0.0, local_priority: bool = false, play_embedded_sound: bool = true, attachment: Dictionary = {}) -> void:
	if ground_defense and attachment.has("tower_shot"):
		if attachment.has("intercept_at"):
			ground_defense.play_intercept(int(attachment.tower_shot),point,angle,attachment.intercept_at)
		else:
			ground_defense.launch(int(attachment.tower_shot),point,angle,int(attachment.get("tower_target",-1)))
		play_embedded_sound = false
	if carrier_defense and attachment.has("base_aa"):
		carrier_defense.launch(attachment.base_aa,point,angle)
	if is_authority:visual_effect.emit(id,point,angle,attachment)
	if headless_worker:return
	if attachment.has("i_field"):
		var index := int(attachment.i_field)
		if index >= 0 and index < actors.size() and actors[index].health.field != null:
			actors[index].health.field.pulse(angle)
		return
	if id == "ToolTap":
		engineering.feedback.play(point,angle,attachment.get("alternate",false),player.position)
		return
	if not Catalog.effects.has(id): return
	if attachment.has("tackle_contact") and is_instance_valid(player) and player.actor_id in attachment.tackle_contact:
		local_priority = true
		combat_event.emit(player, "tackleHit", {})
	var data: Dictionary = Catalog.effects[id]
	if play_embedded_sound and attachment.has("ship_burst"):
		GameAudio.play_at(ship_loss.SECONDARY_SOUND, point, player.position, "Sfx", 1.0, local_priority)
	elif play_embedded_sound and attachment.has("shell_flash") and (attachment.has("shooter") or attachment.shell_flash == combat_fx.BeamBatch.ROTARY_FLASH):
		# Replicas receive a silent flash event, with the weapon identified
		# by its equipped slot. Locally fire() already played the authored SFX.
		var owner_id := int(attachment.get("shooter",attachment.get("actor",-1)))
		var slot := int(attachment.get("slot",-1))
		if owner_id >= 0 and owner_id < actors.size() and slot >= 0 and slot < actors[owner_id].weapon_ids.size():
			GameAudio.play_at(actors[owner_id].weapon_data(slot).get("sound",""), point, player.position)
	elif play_embedded_sound:
		for sound in data.get("sounds", []): GameAudio.play_at(sound, point, player.position, "Sfx", 1.0, local_priority)
	if attachment.has("fire_ignition"):
		if not attachment.has("shield_block"): return
		attachment.block_only = true
	if effects.size() >= 256: return
	# A scoped or free camera may be looking well beyond its follow target.
	if point.distance_squared_to(camera.position + camera.offset) > 4000000: return
	if attachment.get("shell_flash",0) == combat_fx.BeamBatch.ROTARY_FLASH:
		var shooter := int(attachment.get("actor",-1))
		if shooter >= 0 and shooter < actors.size():
			actors[shooter].visual.spin_barrel(int(attachment.get("slot",-1)))
	var duration: float = combat_fx.duration(id)
	if attachment.has("melee_contact"):
		duration = 0.36
	elif attachment.has("tackle_contact"):
		duration = 0.32
	elif attachment.has("reaction"):
		duration = combat_fx.BeamBatch.REACTION_SECONDS[attachment.reaction]
	elif attachment.has("beam_end"):
		duration = combat_fx.BeamBatch.impact_duration(attachment)
	elif attachment.has("bolt_tint"):
		duration = combat_fx.BeamBatch.HEAVY_FLASH_SECONDS if attachment.get("heavy",false) else combat_fx.BeamBatch.FLASH_SECONDS
	elif attachment.has("shell_flash") or attachment.has("shell_hit"):
		duration = combat_fx.BeamBatch.shell_duration(attachment)
	if attachment.has("shield_block"): duration = maxf(duration, combat_fx.BeamBatch.BLOCK_SECONDS)
	var item: Dictionary = effect_pool.pop_back() if not effect_pool.is_empty() else {}
	item.asset = id
	item.position = point
	item.angle = angle
	item.life = duration
	item.duration = duration
	item.attachment = attachment
	combat_fx.BeamBatch.prepare_pulse(item)
	effects.append(item)
	combat_fx.invalidate()

func weapon_impact(weapon: Dictionary, point: Vector2, angle: float, local_priority: bool = false, visual: Dictionary = {}) -> void:
	var blast: float = preload("res://scripts/core/weapon_distances.gd").outer(weapon)
	var melee: bool = weapon.get("type") == "melee" or weapon.has("melee_stage")
	# Preserve the authored sound while rendering the strike above the victim.
	var contact := {"melee_contact":true} if melee else visual
	var sound_source := str(weapon.get("hitEffect", "Cqb_Hit_1" if melee else "Explosion_Hit_1"))
	var generated := visual.has("beam_end") or visual.has("shell_hit") or visual.has("fire_ignition")
	if generated and not Catalog.effects.has(sound_source): sound_source = "Explosion_Hit_1"
	if melee and not Catalog.effects.has(sound_source): sound_source = "Cqb_Hit_1"
	if sound_source == "Explosion_Hit_1_S" and contact.get("cannon_contact", false):
		sound_source = "Explosion_Hit_1"
	asset_effect(sound_source, point, angle, local_priority, not weapon.has("hitSound"), contact)
	if weapon.has("hitSound"):GameAudio.play_at(weapon.hitSound,point,player.position,"Sfx",1.0,local_priority)
	if blast>0:
		if weapon.has("explosionEffect") and not (generated and weapon.has("visualFx")):asset_effect(str(weapon.explosionEffect),point,angle,local_priority,not weapon.has("explosionSound"))
		if weapon.has("explosionSound"):GameAudio.play_at(weapon.explosionSound,point,player.position,"Sfx",1.0,local_priority)

func weapon_event_sound(actor, event: String, details: Dictionary):
	var weapon: Dictionary = actor.weapon_data(int(details.get("slot",actor.slot)))
	var field := "reloadSound" if event=="reloadStart" else "reloadEndSound"
	if event in ["reloadStart","reloadEnd"] and weapon.has(field):return weapon[field]
	return actor.model.audio.get(event,Catalog.audio.get(event))

func _feedback(actor, event: String, details: Dictionary) -> void:
	if event in ["stagger", "daze", "stun"]: actor.arsenal.interrupt_artillery()
	combat_event.emit(actor, event, details)
	if event in ["chargeStart","chargeReady"]:
		var weapon: Dictionary = actor.weapon_data(int(details.get("slot",actor.slot)))
		var effect_key := "chargeEffect" if event=="chargeStart" else "chargeReadyEffect"
		if weapon.has(effect_key):
			var effect := str(weapon[effect_key])
			# The beam pass follows the live barrel from replicated charge state.
			# Do not also broadcast a frozen copy at the initial world position.
			if preload("res://scripts/components/beam_batch.gd").bolt_color(weapon).a > 0:
				if not headless_worker:
					for sound in Catalog.effects.get(effect, {}).get("sounds", []):
						GameAudio.play_at(sound, actor.position, player.position, "Sfx", 1.0, actor == player)
			else:
				asset_effect(effect, actor.visual.muzzle_position(int(details.get("slot", actor.slot))), actor.facing, actor == player)
	if event == "boostStart" and combat_fx != null: combat_fx.ignite(actor)
	if event=="networkShot" and not is_authority:
		if details.has("irradiation"):
			var emitter := int(details.irradiation)
			if emitter >= 0 and emitter < actor.weapon_ids.size() and actor.weapon_data(emitter).has("irradiation"):
				var stream: Dictionary = preload("res://scripts/core/developer_weapon_rules.gd").charged_weapon(actor.weapon_data(emitter))
				stream.runtime_slot = emitter
				projectile_system.irradiation.start(actor,actor.visual.muzzle_position(emitter),Vector2.from_angle(details.bearing),stream)
		if details.has("wrist"): actor.visual.show_wrist_fire(int(details.wrist))
		if details.has("weld"): Welder.present(self,actor,details.weld)
		elif not details.has("irradiation"): GameAudio.play_at(details.get("sound",""),actor.position,player.position,"Sfx",1.0,actor == player)
	if event == "waterTransition" and environment_fx != null and not headless_worker:
		environment_fx.splash(actor.position)
		GameAudio.play_at({"file":"res://assets/effects/water/EnterWater_1.ogg","volume":0.25},actor.position,player.position,"Sfx",1.0,actor == player)
	if event == "evasion":
		if propulsion_fx != null: propulsion_fx.burst(actor,"boostStart",4.0)
		GameAudio.play_at({"file":"res://assets/sounds/duel-BoostStart_1.ogg","volume":0.5},actor.position,player.position,"Propulsion",1.0,actor == player)
	if event == "landing" and (actor.on_foot() or actor.over_water or actor.in_space): return
	if event in ["landing","boostStart"] and propulsion_fx != null: propulsion_fx.burst(actor,event,float(details.get("height",4.0)))
	if event == "explode" and is_authority:
		var underwater: bool = actor.submerged or (actor.over_water and actor.elevation <= 0.0)
		var medium := 2 if actor.in_space else 1 if underwater else 0
		var asset := "Explosion_Space_1" if actor.in_space else "Explosion_Water_1" if underwater else str(actor.model.unit.get("presentation", {}).get("deathEffect", "Explosion_Ground_1"))
		asset_effect(asset, actor.position + actor.visual.position, 0, actor == player, true, {"destruction":medium})
	if event in ["ability", "systemStart"]:
		GameAudio.play_at(details.get("sound"), actor.position, player.position, "Sfx", 1.0, actor == player)
		if details.get("type") in ["armor_purge","ejection"]:
			# The release jets use the old rig's sockets at the hull change.
			# Do not also relay an empty generic flash to every observer.
			GameAudio.play_at(details.get("releaseSound"), actor.position, player.position, "Sfx", 1.0, actor == player)
		elif details.get("type", "") != "overdrive":
			var flash := {"opacity": 0.5} if details.get("type", "") == "flight" else {}
			asset_effect(str(details.get("effect", "")), actor.position, 0.0, actor == player, true, flash)
	elif event == "selfDestruct" and is_authority:
		asset_effect("Explosion_Hit_1",actor.position)
		for target in spatial.nearby_damage(actor.position, float(details.get("radius", 150))):
			if target.team != actor.team: target.apply_weapon_hit({"type":"tackle", "damageComponents": {"shell": details.get("shellDamage", 6000)}, "nativePayload": {"DpDamage": details.get("dp", 500)}}, actor.position, actor)
	var key := event
	var bus := "Sfx"
	if event == "footstep":
		if actor.in_space or actor.motor.track_audio: return
		key = "zakuFootstep" if "ZEON" in actor.model.unit.tags else "footstep"
		bus = "Footsteps"
	elif event in ["boost", "boostStart"]: bus = "Propulsion"
	var sound = weapon_event_sound(actor,key,details)
	if sound != null: GameAudio.play_at(sound, actor.position, player.position, bus, 1.0, actor == player)
	# Burning is attached to the actor for the full status duration.
	const effects_by_event := {"stun": "Stun_1", "daze": "Daze_1", "stagger": "Stagger_1", "shieldBreak": "Explosion_Hit_1"}
	if is_authority and effects_by_event.has(event):
		var attachment := {"actor":actor.actor_id, "reaction":event} if event in ["daze", "stagger", "stun"] else {}
		var point: Vector2 = actor.parts.shield_position(actor) if event == "shieldBreak" else actor.position
		asset_effect(effects_by_event[event], point, actor.facing, actor == player, true, attachment)
	if event == "meleeSwing":
		# BladeTrails owns the swing. The stage metadata still identifies the striking limb.
		GameAudio.play_at(details.get("weapon", {}).get("sound", ""), actor.position, player.position, "Sfx", 1.0, actor == player)

func _capture_occupants(point: Dictionary) -> Array:
	var occupants: Array = []
	var center := Vector2(point.x, point.y)
	var radius_squared := float(point.radius) * float(point.radius)
	# Sample all live positions on the 10 Hz objective tick. Contact resolution
	# and network corrections may move actors after the spatial grid was updated.
	for actor in actors:
		if actor.parked_by >= 0 or actor.hp <= 0 or actor.awaiting_deployment or actor.exploded: continue
		if center.distance_squared_to(actor.position) <= radius_squared: occupants.append(actor)
	return occupants

func _step_objectives(delta: float) -> void:
	if operation!=null:operation.step(delta)
	for point in control_points:
		if point.get("locked",false): continue
		var occupants := _capture_occupants(point)
		var a := 0
		var b := 0
		for actor in occupants:
			if actor.team == 0: a += 1
			else: b += 1
		var step := delta / 8.0
		if breakthrough != null:
			point.units_a = a
			point.units_b = b
			if a == b and a > 0: continue
			step *= Advance.capture_rate(a,b)
		elif a > 0 and b > 0:
			continue
		var owner := 0 if a > b else (1 if b > a else -1)
		if owner < 0:
			point.progress = maxf(0, point.progress - delta / 24) if int(point.owner) < 0 else minf(1, point.progress + delta / 24)
		elif int(point.owner) == owner:
			point.progress = minf(1, point.progress + step)
		elif int(point.owner) >= 0:
			point.progress = maxf(0, point.progress - step)
			if is_zero_approx(float(point.progress)):
				point.progress = 0.0
				point.last_owner = point.owner
				point.lost_at = elapsed
				point.owner = -1
				point.capturing = owner
		elif int(point.capturing) != owner:
			point.progress = maxf(0, point.progress - step)
			if is_zero_approx(float(point.progress)):
				point.progress = 0.0
				point.capturing = owner
		else:
			point.progress = minf(1, point.progress + step)
			# The last 10 Hz step can land at 0.9999999999999999.
			if is_equal_approx(float(point.progress),1.0):
				point.progress = 1.0
				point.owner = owner
				for participant in occupants:
					if participant.team != owner: continue
					_award_score(participant, "captureScore", economy.CAPTURE_POINTS, {"point": str(point.id)})
					_task_event(participant,"capture")
				score_changed.emit()
	if breakthrough != null:
		breakthrough.tick(self)
		if ended: return
	# Resolve dynamic HQ state once per objective tick, not once per unit.
	var supply_zones := {}
	engineering.add_supply_zones(supply_zones)
	for base in Session.city.bases:
		if not city.base_alive(base): continue
		var team := int(base.owner)
		if not supply_zones.has(team): supply_zones[team] = []
		supply_zones[team].append({"center":Vector2(base.x, base.y), "range_squared":pow(base_radius(base), 2)})
	for actor in actors:
		var idle: bool = actor.parked_by < 0 and not actor.awaiting_deployment and actor.hp > 0 and actor.entry_remaining <= 0 and actor.stun_remaining <= 0 and actor.velocity.length_squared() < 4.0 and actor.order_move.length_squared() < 0.0001 and not actor.order_fire and not actor.order_secondary and not actor.boosting and not actor.arsenal.attacking()
		if idle:
			idle = false
			for zone in supply_zones.get(actor.team, []):
				if actor.position.distance_squared_to(zone.center) < zone.range_squared:
					idle = true
					break
		if idle and ai.defending_supply(actor): idle = false
		var previous := float(supply_idle.get(actor.actor_id, 0))
		supply_idle[actor.actor_id] = previous + delta if idle else 0.0
		var active := maxf(0, float(supply_idle[actor.actor_id]) - 2) - maxf(0, previous - 2) if idle else 0.0
		actor.supplying = idle and float(supply_idle[actor.actor_id]) >= 2.0
		if not idle: actor.arsenal.supply_elapsed = 0.0
		if active > 0:
			actor.hp = minf(actor.attributes.hp, actor.hp + actor.attributes.hp * 0.05 * active)
			var remote: bool = network != null and network.owners.remote(actor)
			var before_supply: Array = actor.arsenal.reserves.duplicate() if remote else []
			actor.arsenal.resupply(active)
			if remote: sync_reserve_gain(actor,before_supply)
	city.coverage.queue_redraw()

func sync_reserve_gain(actor: WarCombatActor, before: Array) -> void:
	if before == actor.arsenal.reserves: return
	var grants := []
	for i in before.size(): grants.append(actor.arsenal.reserves[i]-before[i])
	network.events.append(["supply",actor.actor_id,grants])

func base_radius(base: Dictionary) -> float:
	return city.base_radius(base)

func repair_base(actor: WarCombatActor) -> Dictionary:
	var nearest := {}
	var distance := INF
	for base in Session.city.bases:
		if int(base.owner) != actor.team or not city.base_alive(base): continue
		var cost := actor.position.distance_squared_to(Vector2(base.x,base.y))
		if cost < distance:
			distance = cost
			nearest = base
	return nearest

func repair_destination(actor: WarCombatActor) -> Vector2:
	var base := repair_base(actor)
	return spawn_origins[actor.team] if base.is_empty() else Vector2(base.x,base.y)

func presentation_contains(point: Vector2, margin: float = 200.0) -> bool:
	return render_rect.grow(margin).has_point(point)

func deployment_counts(local_base: int) -> Dictionary:
	var counts := {}
	var bases: Array = _origins(player.team)
	if bases.is_empty(): return counts
	for base in bases: counts[str(base.id)] = 0
	for actor in actors:
		if actor.parked_by >= 0 or actor.team != player.team: continue
		var index: int = actor.spawn_index % bases.size()
		if network != null and actor.owner_peer > 0:
			index = int(network.selections.get(actor.owner_peer, {}).get("base", 0))
		if actor == player: index = local_base
		index = clampi(index, 0, bases.size()-1)
		var id := str(bases[index].id)
		counts[id] = int(counts.get(id,0)) + 1
	return counts

const REPAIR_STEP := 10000.0
const REPAIR_POINTS := 50

# Keep partial credit across targets, sorties and host migrations.
func repair_ally(actor: WarCombatActor, target: WarCombatActor, amount: float) -> void:
	if not is_authority or ended or target.team != actor.team or target.hp <= 0 or amount <= 0: return
	var restored := minf(amount, target.attributes.hp - target.hp)
	if restored <= 0: return
	target.hp += restored
	if target == actor or target.parked_by == actor.actor_id: return
	var stats := stats_for(actor)
	var total := float(stats.get("repair_progress", 0.0)) + restored
	var steps := floori(total / REPAIR_STEP)
	stats["repair_progress"] = total - steps * REPAIR_STEP
	if steps > 0:
		_award_score(actor, "repairScore", steps * REPAIR_POINTS, {})

func _award_score(actor: WarCombatActor, event: String, points: float, details: Dictionary) -> void:
	if not is_authority or ended or (points <= 0 and event != "friendlyLoss"): return
	var stats := stats_for(actor)
	stats.points += points
	economy.record_score(actor.actor_id, stats.points)
	# The event codec preserves String keys. Dot assignment creates a StringName.
	details["score"] = points
	combat_event.emit(actor, event, details)

func stats_for(actor) -> Dictionary:
	if not match_stats.has(actor.actor_id):match_stats[actor.actor_id] = {"id":actor.actor_id,"name":actor.pilot_label(),"team":actor.team,"kills":0,"deaths":0,"assists":0,"points":0}
	return match_stats[actor.actor_id]
func interrupt_ai_supply(victim, attacker) -> void:
	if not is_authority or ended or not is_instance_valid(attacker) or attacker.team == victim.team: return
	if victim.hp > 0 and not victim.is_player and victim.owner_peer == 0 and victim.parked_by < 0:
		ai.under_fire(victim)
		if not attacker is WarCombatActor:return
		if victim.supplying or supply_idle.get(victim.actor_id, 0.0) > 0.0 or ai.defending_supply(victim):
			victim.supplying = false
			supply_idle[victim.actor_id] = 0.0
			victim.arsenal.supply_elapsed = 0.0
			ai.interrupt_supply(victim, attacker)

# Confirm applied damage once per burst, including splash, shields and HQ hits.
var last_confirm := {}
func confirm_hit(attacker, weapon: Dictionary, victim_id: int) -> void:
	if not attacker.is_player and attacker.owner_peer <= 0: return
	if elapsed - float(last_confirm.get(attacker.actor_id, -1.0)) < 0.055: return
	last_confirm[attacker.actor_id] = elapsed
	var silent := str(weapon.get("type","")) in ["melee","tackle"] or weapon.has("melee_stage")
	combat_event.emit(attacker, "hitConfirm", {"victim":victim_id, "silent":silent})

func record_damage(victim, attacker, damage: float = 0.0, weapon_category: String = "", weapon: Dictionary = {}) -> void:
	if not is_authority or ended: return
	# The tower owns the kill. Register the builder just before die() resolves assists.
	if attacker == null and victim.hp <= 0 and weapon.has("tower_builder"):
		var builder := int(weapon.tower_builder)
		if builder >= 0 and builder < actors.size() and actors[builder].team != victim.team:
			damage_contributors.get_or_add(victim.actor_id,{})[builder] = weapon_category
		return
	if not is_instance_valid(attacker) or attacker.team==victim.team:return
	if damage > 0:
		interrupt_ai_supply(victim, attacker)
		if not weapon.is_empty(): confirm_hit(attacker, weapon, victim.actor_id)
	if not damage_contributors.has(victim.actor_id):damage_contributors[victim.actor_id]={}
	damage_contributors[victim.actor_id][attacker.actor_id]=weapon_category
	if damage > 0: _task_event(attacker,"damage",victim,weapon_category,roundi(damage))

func unit_render_rect() -> Rect2:
	var area := render_rect.grow(150)
	return Rect2(area.get_center() - area.size * 0.625, area.size * 1.25)

func _defense_hit(building: Dictionary, attacker, weapon: Dictionary) -> void:
	if not is_authority or ended or not attacker is WarCombatActor or attacker.team == building.owner: return
	confirm_hit(attacker,weapon,-1)
	if not building.get("online",true) or building.get("bounty_paid",false): return
	var kind: String = "tower" if building.has("parent_hq") else building.kind
	var cost := preload("res://scripts/maps/field_structures.gd").combat_cost(kind)
	if cost <= 0: return
	var contributors: Dictionary = building.get_or_add("defense_contributors",{})
	if building.hp > 0:
		contributors[attacker.actor_id] = true
		return
	# Only the actual killing blow awards points. Parent HQ collapse and
	# network health updates never pass through this damage handler.
	building.bounty_paid = true
	_award_score(attacker,"structureScore",cost * economy.KILL_MULTIPLIER,{"kind":kind})
	for id in contributors:
		if id < 0 or id >= actors.size() or actors[id] == attacker or actors[id].team == building.owner: continue
		_award_score(actors[id],"structureAssistScore",cost,{"kind":kind})
	building.erase("defense_contributors")
	score_changed.emit()

func _headquarters_hit(id: String, team: int, damage: float, attacker, weapon: Dictionary = {}) -> void:
	if not is_authority or ended or not is_instance_valid(attacker) or attacker.team==team:return
	if damage > 0: confirm_hit(attacker, weapon, -1)
	base_threat_until[team]=elapsed+15.0
	if damage > 0: _task_event(attacker,"damage",null,str(attacker.weapon_data().get("category","")),roundi(damage),"main_base")
	var hq:Dictionary=city.buildings[id]
	if not hq_contributions.has(id):hq_contributions[id]={}
	var previous:float=hq_contributions[id].get(attacker.actor_id,0.0)
	var total:float=minf(hq.max_hp,previous+damage)
	hq_contributions[id][attacker.actor_id]=total
	var before_percent:=floori(previous/float(hq.max_hp)*100+0.0000001)
	var after_percent:=floori(total/float(hq.max_hp)*100+0.0000001)
	var points:=(after_percent-before_percent)*HQ_POINTS_PER_PERCENT
	if points>0:
		_award_score(attacker, "baseDamageScore", points, {"base": id})
	_deduct_hq_strength(team, 0.5 * damage / float(hq.max_hp))
	score_changed.emit()
	# Award destruction participation before saving results on a fatal hit.
	if operation==null and gauge[team]<=0 and hq.hp>0:finish_match()

func _deduct_hq_strength(team: int, fraction: float) -> void:
	var count:int=Session.city.bases.filter(func(base):return int(base.owner)==team).size()
	var share := Session.initial_strength()*preload("res://scripts/core/map_rules.gd").HQ_STRENGTH_SHARE/maxi(1,count)
	var loss:=fraction*share+float(hq_gauge_fraction[team])
	var whole:=floori(loss+0.0000001)
	hq_gauge_fraction[team]=maxf(0,loss-whole)
	gauge[team]=maxi(0,int(gauge[team])-whole)

func _headquarters_destroyed(id: String, team: int, _attacker) -> void:
	if not is_authority or ended or hq_rewards_paid.has(id):return
	hq_rewards_paid[id]=true
	_deduct_hq_strength(team, 0.5)
	if is_instance_valid(_attacker): _task_event(_attacker,"kills",null,str(_attacker.weapon_data().get("category","")),1,"main_base")
	var threshold:float=city.buildings[id].max_hp*HQ_ASSIST_PERCENT/100.0
	for actor in actors:
		if actor.team==team:continue
		if float(hq_contributions.get(id,{}).get(actor.actor_id,0.0))+0.0000001<threshold:continue
		_award_score(actor, "baseScore", HQ_DESTROY_BONUS, {"base": id})
	if not Session.city.bases.any(func(base):return int(base.owner)==team and city.base_alive(base)):
		gauge[team]=0
	score_changed.emit()
	if operation==null and gauge[team]<=0:finish_match()
