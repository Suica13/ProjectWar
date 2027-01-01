extends Node
const THREAT_REFRESH_SECONDS := 0.1
enum Drive { RETREAT = 1, CAPTURE = 2, REPAIR = 4, VEHICLE = 8, SCOPED = 16, ARTILLERY = 32, CHASE = 64, TARGET = 128 }
# Do not instantiate a combat module when the relay only loads the script.
static var _drive: RefCounted:
	get:
		if _drive == null: _drive = preload("res://scripts/core/battle_backend.gd").required("WarAiDrive")
		return _drive
var next_threat_refresh := -INF
const Threats = preload("res://scripts/ai/threats.gd")
const Perception = preload("res://scripts/ai/perception.gd")
const StructureCombat = preload("res://scripts/ai/structure_combat.gd")
const Combat = preload("res://scripts/ai/combat.gd")
const Formation = preload("res://scripts/ai/formation.gd")
const Objectives = preload("res://scripts/ai/objectives.gd")
const Staging = preload("res://scripts/ai/staging.gd")
const Navigation = preload("res://scripts/ai/navigation.gd")
var orders = preload("res://scripts/ai/orders.gd").new()
var world: WarBattleWorld
var memory: Dictionary = {}
var formation_choices: Dictionary = {}
var formation_costs: Dictionary = {}
var threat_field := preload("res://scripts/core/battle_backend.gd").required("WarThreatField")
var threat_slots: Array = []
var threat_vectors := PackedVector2Array()
var threat_values := PackedFloat64Array()
var threat_cells := 0
var target_pressure: Dictionary = {}
var _pressure_revision := 0
var station_rings: Dictionary = {}
var station_codes: Dictionary = {}

func _state(actor: WarCombatActor) -> Dictionary:
	if not memory.has(actor.actor_id): memory[actor.actor_id] = {"target": null, "rethink": 0.0, "personality": actor.actor_id % 3, "next_tackle": world.elapsed + 20.0 + float(actor.actor_id % 13)}
	return memory[actor.actor_id]

func under_fire(actor: WarCombatActor) -> void:
	var state:=_state(actor)
	Staging.exposed(actor,state,world.elapsed)

func interrupt_supply(actor: WarCombatActor, attacker: WarCombatActor) -> void:
	var state := _state(actor)
	var responding := world.elapsed < float(state.get("defend_until", 0))
	state.defend_until = world.elapsed + 4.0
	state.next_decision = 0.0
	if attacker.hp > 0 and not attacker.awaiting_deployment:
		state.target = attacker
		state.rethink = world.elapsed + 1.0
		if not responding: state.fire_after = world.elapsed + 0.18

func defending_supply(actor: WarCombatActor) -> bool:
	return memory.has(actor.actor_id) and world.elapsed < float(memory[actor.actor_id].get("defend_until", 0))

# Keep commands, reloads and changes to AI memory in their original order.
# Only searches that read the immutable decision snapshot can run together.
func prepare_targets(indices: PackedInt32Array, count: int) -> void:
	var slots := PackedInt32Array()
	var ranges := PackedFloat64Array()
	for i in count:
		var index := indices[i]
		# Most candidates already have a target or are still on cooldown.
		# Reject those before accessing the actor and its native state.
		if memory.has(index):
			var state: Dictionary = memory[index]
			if world.elapsed < float(state.get("next_decision",0)) or not Perception.needs_search(state,world.elapsed): continue
		var actor: WarCombatActor = world.actors[index]
		if actor.relief != null or actor.awaiting_deployment or actor.emergency_return_remaining >= 0: continue
		slots.append(index)
		ranges.append(Perception.perception_radius(actor))
	if not slots.is_empty():
		world.spatial.decisions.prepare_targets(slots,ranges,target_pressure,_pressure_revision)

func think(actor: WarCombatActor) -> void:
	world.ai_updates += 1
	var state := _state(actor)
	if actor.emergency_return_remaining >= 0:
		if world.elapsed<float(state.get("next_safety_check",0.0)):return
		state.next_safety_check=world.elapsed+0.2
		if not Staging.unsafe(self,actor,state.target):return
		actor.cancel_emergency_return()
		Staging.exposed(actor,state,world.elapsed)
		state.next_decision=0.0
	if world.elapsed < float(state.get("next_decision", 0)): return
	var personality: int = int(state.get("personality", actor.actor_id % 3)) # 0 melee, 1 ranged, 2 survival
	state.next_decision = world.elapsed + (0.18 if personality == 0 else 0.22 if personality == 1 else 0.32)
	var objective: Dictionary
	if world.breakthrough != null:
		objective = world.breakthrough.objective(world.control_points,actor)
		if world.breakthrough.retreat_until > 0:
			var rally: Vector2 = Staging.station(self,actor,state,objective.point,false) if objective.has("point") else objective.position
			var direction := Staging.approach(world,actor,state,rally)
			world.submit_ai_command(actor.actor_id,{"move":direction,"aim":direction,"target":rally,
				"boost":direction.length_squared()>0.25 and not actor.boost_exhausted,"fire":false,"secondary":false})
			return
	else:
		# Commanded squads do not need an HQ and point scan unless the
		# order has expired or its target has disappeared.
		const UNASSIGNED := {}
		objective = orders.objective(actor, state, UNASSIGNED, world.elapsed)
		if objective.is_empty(): objective = attack_objective(actor)
	var target = Perception.choose(self,actor,state,personality)
	var destination: Vector2 = objective.position
	var weapons := actor.arsenal
	var ranged_empty: bool = weapons.native_kernel.prepare_supply()
	var retreat: bool = _drive.retreat(actor.state_kernel, personality, state.get("retreat",false), ranged_empty)
	state.retreat = retreat
	# Keep the repair goal, but fight back until the base has been quiet for a while.
	if defending_supply(actor): retreat = false
	var base := world.repair_base(actor) if retreat else {}
	if retreat and base.is_empty(): retreat = false
	var capturing: bool = not retreat and target == null and objective.has("point")
	var repairing := false
	if retreat:
		if Staging.return_if_safe(self,actor,state,base,target): return
		var center := Vector2(base.x,base.y)
		var radius := world.base_radius(base)
		repairing = actor.position.distance_to(center) < radius - 30.0
		destination = center if repairing else Staging.station(self,actor,state,base,true)
	elif capturing:
		destination = Staging.station(self,actor,state,objective.point,false)
	else:
		if world.breakthrough == null or retreat:
			if state.erase("station_id") and not station_codes.is_empty():
				world.spatial.native_grid.release_station(actor.actor_id)
	state.braking = false
	var plan:Dictionary=Combat.plan(self,actor,state,target,destination,retreat,personality)
	var aim:Vector2=plan.aim
	var move:Vector2=plan.move
	var fire:bool=plan.fire
	var secondary:bool=plan.secondary
	var guard:bool=plan.guard
	var selected:int=plan.slot
	var clear:bool=plan.clear
	var distance:float=plan.distance
	destination=plan.destination
	if not clear or retreat or target == null:
		if repairing: move = Vector2.ZERO
		elif capturing or retreat: move = Staging.approach(world,actor,state,destination)
		else: move = Navigation.follow(world, actor, state, destination)
		if target == null:
			aim = move
			if actor.in_space:
				# Counter-thrust may point backwards. Keep looking at the goal.
				aim = actor.position.direction_to(destination) if actor.position.distance_to(destination) > 60 else Vector2.from_angle(actor.facing)
	if target == null and not retreat:
		StructureCombat.engage(self,actor,state,plan,destination,objective.hq,{},move)
		if plan.clear:
			aim=plan.aim;move=plan.move;fire=plan.fire;secondary=plan.secondary;selected=plan.slot;clear=true
			distance=plan.distance
	if plan.get("structure",false):
		# The enemy behind cover remains in memory. Suppress unit-only
		# commands (tackle, flight, aim_actor) while aiming at a structure.
		target=null
		destination=plan.target
	# Assault groups keep moving into the circle while firing. Support and
	# artillery retain their standoff behaviour and all actors can still dodge.
	if world.breakthrough != null and clear and not retreat and target != null and actor.spawn_index % 3 != 2 and not plan.scoped and int(plan.artillery_slot) < 0:
		var point: Dictionary = objective.point
		if actor.position.distance_to(objective.position) > float(point.radius) * 0.87:
			var station := Staging.station(self,actor,state,point,false)
			move = Staging.approach(world,actor,state,station)
	var order:Dictionary=state.get("order",{})
	if not order.is_empty() and not retreat:
		if order.kind in ["move","patrol"] or order.kind=="hold" and actor.position.distance_squared_to(objective.position)>float(order.radius)*float(order.radius):
			move=Navigation.follow(world,actor,state,objective.position)
		elif order.kind=="hold" and target==null:move=Vector2.ZERO
	var intent := 0
	if retreat: intent |= Drive.RETREAT
	if capturing: intent |= Drive.CAPTURE
	if repairing: intent |= Drive.REPAIR
	if not actor.motor.vehicle.is_empty(): intent |= Drive.VEHICLE
	if plan.scoped: intent |= Drive.SCOPED
	if int(plan.artillery_slot)>=0: intent |= Drive.ARTILLERY
	if target != null:
		intent |= Drive.TARGET
		if distance > 100 and not weapons.plans[selected].ranged: intent |= Drive.CHASE
	var steer: Vector3 = _drive.steer(actor.state_kernel, state, world.spatial.native_grid,
		threat_field if threat_cells > 0 else null, move, world.elapsed, personality, intent,
		distance, actor.motor.boost_capacity, actor.motor.speeds[6], Staging.SPACING)
	move = Vector2(steer.x, steer.y)
	var flags := int(steer.z)
	if flags & 2: guard = true
	var wants_system := false
	if not repairing and target != null and actor.hp < actor.attributes.hp*0.65 and actor.abilities.cooldown <= 0 and actor.abilities.active.is_empty():
		var system: Dictionary = actor.abilities.system_spec()
		wants_system = not system.is_empty() and actor.hp > actor.attributes.hp*float(system.get("minHp",0))
	var wants_exit: bool = not repairing and not actor.abilities.ejection_spec.is_empty() and actor.hp > 0 and actor.hp < actor.attributes.hp * 0.25 and actor.sfs_unit.is_empty()
	if repairing or wants_system or wants_exit: fire = false; secondary = false; guard = false
	var tackle: bool = world.elapsed >= float(state.get("next_tackle", 0)) and target != null and clear and not retreat and distance <= WarCombatActor.RADIUS * 3.0 and target.arsenal.melee_active() and actor.UnitEnvironment.melee_contact(actor,target) and actor.tackle_cooldown <= 0 and not actor.boost_exhausted and world.melee_system.tackle_grade(actor) > 0 and Vector2.from_angle(actor.facing).dot(actor.position.direction_to(target.position)) > 0.7 and randf() < 0.002
	if tackle: state.next_tackle = world.elapsed + 45.0 + float(actor.actor_id % 16)
	var capacity := actor.capacity(selected)
	var command:Dictionary={"tackle": tackle,"move": move, "aim": aim, "target": plan.target if int(plan.artillery_slot)>=0 else actor.position + aim if target != null else destination, "scoped":plan.scoped, "fire": fire and not guard,
		"secondary": secondary and not guard, "slot": selected, "guard": guard,
		"boost": bool(flags & 1),
		"system": wants_system and not wants_exit, "transform": wants_exit,
		"flight": bool(flags & 4),
		"reload": capacity > 0 and weapons.native_kernel.rounds_left(selected) < capacity * (0.4 if target == null else 0.01)}
	if int(plan.artillery_slot)>=0 and not repairing and not wants_system and not wants_exit and not guard:command.artillery_slot=int(plan.artillery_slot)
	if actor.relief != null and target != null and clear: command.aim_actor = target.actor_id
	if command.fire or command.secondary or command.tackle or command.has("artillery_slot"):
		Staging.exposed(actor,state,world.elapsed)
	world.submit_ai_command(actor.actor_id,command)
func make_formation(team: int, serial: int) -> Array:
	var slots := Formation.make_formation(self, team, serial)
	if world.breakthrough != null and not world.breakthrough.permits(slots[0]):
		var first := slots.find_custom(func(config): return world.breakthrough.permits(config))
		if first >= 0:
			var old: Dictionary = slots[0]
			slots[0] = slots[first]
			slots[first] = old
	return slots

func prepare() -> void:
	station_codes.clear()
	var refresh := world.elapsed >= next_threat_refresh
	if refresh:
		next_threat_refresh = world.elapsed + THREAT_REFRESH_SECONDS
		Threats.prepare(self)
		_pressure_revision += 1
	if refresh or threat_cells > 0:
		_sample_threats(refresh)

# Keep references in the same slots until the next threat refresh. A pooled
# shot may have expired, changed team or been reused since the last grid build.
var _threat_rows := PackedInt32Array()

func _sample_threats(refresh: bool) -> void:
	var slots: Array = threat_slots
	var query = world.projectile_system.native_query
	_threat_rows.resize(slots.size() if refresh else 0)
	if refresh:
		for i in slots.size():
			var shot: Threats.Flights.Shot = slots[i]
			_threat_rows[i] = shot.flight_row if shot.view != null and shot.view.native == query and not shot.ground else -1
	# Stable C# flight rows stay entirely in the simulator. Preserve the
	# original Shot alias if it is detached or recycled between refreshes.
	var external: PackedInt32Array = threat_field.sample_flights(query, _threat_rows, refresh)
	var n := external.size()
	threat_vectors.resize(n*2)
	threat_values.resize(n*4)
	for i in n:
		var shot: Threats.Flights.Shot = slots[external[i]]
		var j := i*4
		threat_values[j] = shot.life
		if shot.life <= 0: continue
		threat_vectors[i*2] = shot.destination if shot.ground else shot.position
		threat_vectors[i*2+1] = shot.direction
		threat_values[j+1] = shot.speed
		threat_values[j+2] = float(shot.weapon.get("mortar",Threats.NO_MORTAR).get("blastRadius",150))+60 if shot.ground else 0
		threat_values[j+3] = shot.owner.team if is_instance_valid(shot.owner) else -2147483648
	threat_cells = threat_field.update(threat_vectors,threat_values,refresh)

func avoid_projectiles(actor:WarCombatActor)->Vector2:
	return Threats.avoid_projectiles(self,actor)

# Fixed combat perception, independent of any client camera or zoom.
func in_sight(actor: WarCombatActor, target: WarCombatActor) -> bool:
	return Perception.in_sight(actor,target)

static func terrain_eligible(unit: Dictionary) -> bool:
	var terrain := "space" if Session.city.get("environment", "") == "space" else "ground"
	return float(unit.get("stats", {}).get("adaptability", {}).get(terrain, 0)) >= 90

static func melee_engage_range(weapon: Dictionary) -> float:
	var combos: Array = weapon.get("combos", [])
	var travel := 0.0 if combos.is_empty() else float(combos[0].get("additionalMovementBaseDistance", 0)) * 26.0
	return float(weapon.get("tuning", {}).get("range", 150)) + travel + 80.0

# Only valid for one decision. A mode switch, member loss or remote
# correction is observed on the next call, even within the same frame.
static func inventory(actor: WarCombatActor) -> PackedByteArray:
	var weapons := actor.arsenal
	var stock: PackedByteArray = _drive.read_stock(actor.state_kernel, weapons.plans.size())
	for index in weapons.simulated_slots:
		if stock[index] and not Combat.operable(actor,index): stock[index] = 0
	return stock

# AI boost pulses must never resemble the player's 0.3 s double-tap dodge.
static func update_boost(state: Dictionary, now: float, requested: bool, stop: bool, ready: bool) -> bool:
	return _drive.update_boost(state, now, requested, stop, ready)

func attack_objective(actor: WarCombatActor) -> Dictionary:
	return Objectives.choose(world, actor)

func issue_order(actor_id: int, source: String, order: Dictionary) -> bool:
	if not world.is_authority:return false
	var actor=world.actors[actor_id] if actor_id>=0 and actor_id<world.actors.size() else null
	if actor==null or actor.is_player or actor.owner_peer>0:return false
	if not orders.issue(actor_id,source,order,world.elapsed):return false
	if memory.has(actor_id):memory[actor_id].next_decision=0;memory[actor_id].rethink=0
	return true
func clear_order(actor_id: int, source: String = "") -> void:
	if not world.is_authority:return
	orders.clear(actor_id,source)
	if memory.has(actor_id):memory[actor_id].next_decision=0;memory[actor_id].rethink=0
