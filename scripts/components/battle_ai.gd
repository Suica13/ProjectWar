extends Node
const THREAT_REFRESH_SECONDS := 0.1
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
var Navigation: RefCounted:
	get: return _drive
var orders = preload("res://scripts/core/battle_backend.gd").required("WarAiOrders")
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
	_drive.exposed(actor.state_kernel, _state(actor), world.elapsed)

func interrupt_supply(actor: WarCombatActor, attacker: WarCombatActor) -> void:
	_drive.interrupt_supply(actor.state_kernel, _state(actor), attacker.state_kernel, world.elapsed)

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

# The director owns the round. These adapters only expose map and scene queries.
func think_roster(indices: PackedInt32Array, count: int, single = null) -> void:
	_drive.decide(world, self, world.spatial.native_grid, Perception.director, orders,
			target_pressure, threat_field if threat_cells > 0 else null, world.breakthrough,
			world.elapsed, Staging.SPACING, indices, count, single)

func think(actor: WarCombatActor) -> void:
	think_roster(PackedInt32Array(), 1, actor.state_kernel)

func _in_danger(actor, target) -> bool:
	return Staging.unsafe(self, actor, target)

func _station(actor, state, site, supply: bool) -> Vector2:
	return Staging.station(self, actor, state, site, supply)

func _capture(actor, state, target, destination, retreat, personality) -> Dictionary:
	return Combat.capture(self, actor, state, target, destination, retreat, personality)

func _resolve_structure(actor, state, plan, point, hq, hit, move) -> void:
	StructureCombat.engage(self, actor, state, plan, point, hq, hit, move)

func _can_tackle(actor: WarCombatActor, target: WarCombatActor) -> bool:
	return target.arsenal.melee_active() and actor.UnitEnvironment.melee_contact(actor,target) and world.melee_system.tackle_grade(actor) > 0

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
