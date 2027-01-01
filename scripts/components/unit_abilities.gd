extends Node
var actor: WarCombatActor
var by_type: Dictionary = {}
var by_id: Dictionary = {}
var active: Dictionary = {}:
	set(value):
		active = value
		if actor != null:
			actor.state_kernel.bind_system(not value.is_empty(), value.get("id") == "EXAM",
				str(value.get("type", "")), value.has("selfDestruct"), float(value.get("hpDrain", 0)),
				float(value.get("stopHp", 0.1)), float(value.get("boostConsumptionMultiplier", 1.0)),
				float(value.get("boostRecoveryMultiplier", 1.0)), float(value.get("speedMultiplier", 1.0)))
var flight_spec: Dictionary = {}:
	set(value):
		flight_spec = value
		if actor != null:
			actor.state_kernel.bind_flight(not value.is_empty(), actor.model.get("flight_armament", false),
				float(value.get("heatPerSecond", 12)), float(value.get("cooldown", 0.5)), float(value.get("height", 30)))
var transform_spec: Dictionary = {}:
	set(value):
		transform_spec = value
		if actor != null: actor.state_kernel.bind_transform(not value.is_empty(), value.get("deploymentMode", false))
var ejection_spec: Dictionary = {}
var primary_system: Dictionary = {}
var boost_system: Dictionary = {}
var detonation: Dictionary = {}
const EVASION_DURATION := 0.70
# Match WarUnitState.Actions.AbilityEvent. No callback for steady flight or active clocks.
enum AbilityEvent { EVADE, HOLD, FLIGHT, SPACE_LOADOUT, TRANSFORM, DEAD, DETONATE, DRAINED, EXPIRED }
var age: float:
	get: return actor.combat_view.skill_age
	set(value): actor.state_kernel.skill_age = value
var charging_id: String:
	get: return actor.state_kernel.charging_id
	set(value): actor.state_kernel.charging_id = value
var detonation_remaining: float:
	get: return actor.state_kernel.detonation_remaining
	set(value): actor.state_kernel.detonation_remaining = value
var remaining: float:
	get: return actor.combat_view.skill_remaining
	set(value): actor.state_kernel.skill_remaining = value
var cooldown: float:
	get: return actor.combat_view.skill_cooldown
	set(value): actor.state_kernel.skill_cooldown = value
var charge: float:
	get: return actor.combat_view.skill_charge
	set(value): actor.state_kernel.skill_charge = value
var held: bool:
	get: return actor.combat_view.skill_held
	set(value): actor.state_kernel.skill_held = value
var flight_held: bool:
	get: return actor.combat_view.flight_held
	set(value): actor.state_kernel.flight_held = value
var transform_held: bool:
	get: return actor.combat_view.transform_held
	set(value): actor.state_kernel.transform_held = value
var flying: bool:
	get: return actor.combat_view.flying
	set(value): actor.state_kernel.flying = value
var transformed: bool:
	get: return actor.combat_view.transformed
	set(value): actor.state_kernel.transformed = value
var evasion: float:
	get: return actor.combat_view.evasion
	set(value): actor.state_kernel.evasion = value
var evade_until: float:
	get: return actor.combat_view.evade_until
	set(value): actor.state_kernel.evade_until = value
var evade_direction: Vector2:
	get: return actor.state_kernel.evade_direction
	set(value): actor.state_kernel.evade_direction = value
var last_boost_tap: float:
	get: return actor.state_kernel.last_boost_tap
	set(value): actor.state_kernel.last_boost_tap = value
var boost_held: bool:
	get: return actor.combat_view.boost_held
	set(value): actor.state_kernel.boost_held = value
var form_cooldown: float:
	get: return actor.combat_view.form_cooldown
	set(value): actor.state_kernel.form_cooldown = value

func evasion_rotation(extrapolation: float = 0.0) -> float:
	return actor.state_kernel.evasion_rotation(extrapolation)

func has_passive(id: String) -> bool: return by_id.has(id)
func find_type(types: Array) -> Dictionary:
	for type in types:
		if by_type.has(type): return by_type[type]
	return {}
func refresh_specs() -> void:
	by_type.clear(); by_id.clear()
	for ability in actor.model.unit.get("abilities", []):
		by_id[ability.id] = ability
		if not by_type.has(ability.type): by_type[ability.type] = ability
	flight_spec = find_type(["flight"]); transform_spec = find_type(["transform"])
	ejection_spec = find_type(["ejection"])
	primary_system = {}; boost_system = find_type(["fullboost", "overboost"])
	for spec in actor.model.unit.get("abilities", []):
		if spec.type in ["overdrive", "overboost", "fullboost", "armor_purge"]: primary_system = spec; break
	# Snapshots can arrive partway through the animation. Keep the spec for
	# playback only, not in the new hull's activatable skills.
	if actor.model.has("purge_source"): by_id[actor.model.purge_source.id] = actor.model.purge_source
	actor.state_kernel.part_damage = actor.broken_parts
	actor.state_kernel.mount_info = actor.sfs_unit
	actor.state_kernel.bind_skills(by_id, not ejection_spec.is_empty(), not ejection_spec.is_empty()
		or not primary_system.is_empty() or not boost_system.is_empty() or not flight_spec.is_empty()
		or not transform_spec.is_empty() or has_passive("emergency_evasion"))
	if not active.is_empty():by_id[active.id]=active

func reset() -> void:
	active = {}
	detonation = {}
	actor.state_kernel.reset_skills()
	refresh_specs()

# A stick crossing the boost threshold is a hold, never a button tap.
func hold_stick_boost() -> void:
	actor.state_kernel.hold_stick_boost()

func _boost_multiplier() -> float:
	return float(active.get("boostConsumptionMultiplier", 1.0)) if active.get("type", "") == "fullboost" else 1.0

func boost_action_cost(amount: float) -> float:
	return actor.state_kernel.boost_cost(amount, _boost_multiplier())

func has_evasion_control() -> bool:
	return actor.sfs_unit.is_empty() and has_passive("emergency_evasion")

func try_evade() -> bool:
	if not actor.state_kernel.evade(actor.motor.boost_capacity, preload("res://scripts/core/unit_balance.gd").ACTION_HEAT,
			EVASION_DURATION, has_evasion_control(), actor.arsenal.action_locked(), actor.order_move,
			Vector2.from_angle(actor.facing)): return false
	actor.motor.boost_impulse_pending = false
	actor.arsenal.clear_pending(); actor.arsenal.combo = -1
	actor.visual.state_clip = ""; actor.visual.attack_clip = ""; actor.visual.pose_valid = false
	actor.feedback.emit(actor, "evasion", {})
	return true
func form_blocked() -> bool:
	return actor.state_kernel.form_blocked(not actor.sfs_unit.is_empty(), not actor.broken_parts.is_empty())

func cancel_damaged_form() -> void:
	if actor.broken_parts.is_empty(): return
	if actor.broken_parts.has("head"):
		if active.get("id","") == "EXAM": finish_system()
		if charging_id == "EXAM":
			charge = 0.0
			charging_id = ""
	flying = false
	if transformed or actor.config.get("transformed",false):
		transformed = false
		actor.change_form(false)

func step(delta: float) -> void:
	actor.state_kernel.step_abilities(delta)

func _dispatch_ability(delta: float, event: int) -> void:
	match event:
		AbilityEvent.EVADE:
			try_evade()
		AbilityEvent.HOLD:
			_hold_system(delta)
		AbilityEvent.FLIGHT:
			actor.feedback.emit(actor, "ability", _cue(flight_spec))
		AbilityEvent.SPACE_LOADOUT:
			var flight := flight_spec
			actor.change_form(transformed)
			form_cooldown = float(flight.get("cooldown", 0.5))
		AbilityEvent.TRANSFORM:
			var transform := transform_spec
			actor.change_form(transformed)
			form_cooldown = float(transform.get("cooldown", 0.5))
			actor.feedback.emit(actor, "ability", _cue(transform))
			transform_held = actor.order_transform
		AbilityEvent.DEAD:
			cancel_on_death()
		AbilityEvent.DETONATE:
			var payload := detonation.duplicate(true)
			detonation.clear()
			actor.feedback.emit(actor,"selfDestruct",payload)
			actor.die(actor)
		AbilityEvent.DRAINED:
			actor.die(null)
		AbilityEvent.EXPIRED:
			finish_system()

# Combat feedback is also sent over the network. Both peers already have the
# rig, textures and weapon definitions for this ability in their catalog.
static func _cue(spec: Dictionary) -> Dictionary:
	var cue := {}
	for key in ["id", "type", "sound", "releaseSound", "effect"]:
		if spec.has(key): cue[key] = spec[key]
	return cue

func replicate_system(id: String) -> void:
	if active.get("id", "") == id: return
	var previous := active
	active = by_id.get(id, {})
	# Set active before rebuilding the rig so refresh_specs keeps the source
	# ability even when the new loadout omits it.
	if not actor.model.has("purge_source") and (previous.has("form") or active.has("form")):
		_system_visual(active)
	detonation = active.get("selfDestruct", {}).duplicate()

func _system_visual(spec: Dictionary) -> void:
	var base: Dictionary = Session.model(actor.config)
	var form:Dictionary=spec.get("form",{})
	var next:Dictionary=preload("res://scripts/core/unit_form.gd").apply(base,form)
	var runtime:bool=["unit","weapons","abilities","main_slots","secondary_slots","skills"].any(func(key):return form.has(key)) or actor.get_meta("authored_system_form",false)
	actor.set_meta("authored_system_form",["unit","weapons","abilities","main_slots","secondary_slots","skills"].any(func(key):return form.has(key)))
	if runtime:actor.apply_runtime_model(next)
	else:
		actor.model=next;actor.visual.model=next;actor.visual.build_model()

func speed_multiplier() -> float: return float(active.get("speedMultiplier", 1))
func attack_bonus(kind: String) -> float: return float(active.get("attackBonus", {}).get(kind, 0))
func system_spec(boost_only: bool = false) -> Dictionary:
	var spec := boost_system if boost_only else primary_system
	if spec.get("id","") == "EXAM" and actor.broken_parts.has("head"): return {}
	return spec
func can_start(spec: Dictionary) -> bool:
	if spec.is_empty(): return false
	return actor.state_kernel.system_gate(str(spec.get("id","")), str(spec.get("type","")),
		actor.broken_parts.has("head"), spec.get("permanent", false), str(actor.config.get("authored_form","")),
		not actor.sfs_unit.is_empty() or not actor.clash.is_empty(), actor.arsenal.action_locked(),
		actor.arsenal.melee_active(), actor.arsenal.has_pending(), not active.is_empty(),
		active.get("type") == "fullboost", actor.attributes.hp * float(spec.get("minHp", 0)))

func update_system(delta: float, input_allowed: bool = true) -> void:
	actor.state_kernel.step_system(delta, input_allowed)

func _hold_system(delta: float) -> void:
	var state := actor.state_kernel
	var ejecting := actor.order_transform and not ejection_spec.is_empty()
	var spec := ejection_spec if ejecting else system_spec(actor.order_boost_system)
	if not state.charge_system(delta, true, ejecting, can_start(spec),
			str(spec.get("id", "")), float(spec.get("chargeSeconds", 1.0))): return
	if spec.type in ["armor_purge","ejection"]:
		if purge_armor(spec):
			actor.feedback.emit(actor,"systemStart",_cue(spec))
		return
	active = spec
	state.activate_system(float(spec.get("duration", 60)), float(spec.get("cooldown", 30)), false,
		spec.type == "overboost", spec.has("selfDestruct"), float(spec.get("heal", 0)),
		actor.attributes.hp, actor.get_parent().is_authority)
	if spec.has("selfDestruct"): detonation = spec.selfDestruct.duplicate(true)
	actor.arsenal.charge = 0; actor.arsenal.charge_slot = -1; actor.arsenal.secondary_charge = 0; actor.arsenal.secondary_charge_slot = -1
	if spec.get("permanent",false):actor.config["authored_form"]=str(spec.id)
	if spec.has("form"): _system_visual(spec)
	actor.feedback.emit(actor,"systemStart",_cue(spec))

func purge_armor(spec: Dictionary) -> bool:
	var ejecting: bool = spec.get("type") == "ejection"
	if not actor.state_kernel.purge_allowed(ejecting, not ejection_spec.is_empty(), spec.get("type") == "armor_purge",
			actor.config.has("authored_form"), str(actor.config.get("authored_form", ""))): return false
	var config := actor.config.duplicate(true)
	config.authored_form = spec.id
	# A developer may be testing an unsaved kit. Resolve the current draft's
	# target directly instead of looking up the last saved version of the kit.
	var next := Catalog.purged_model(actor.model,spec,config) if OS.has_feature("editor") and Session.room.get("training",false) else Session.model(config)
	if next.get("purge_source",{}).get("id") != spec.id: return false
	var world = actor.get_parent()
	if actor.presentation_active and actor.visible and not actor.silhouette and world is WarBattleWorld and not world.headless_worker and world.part_debris != null:
		world.part_debris.shed_armor(actor,ejecting)
	active = spec
	actor.config = config
	actor.state_kernel.activate_system(float(spec.get("duration", 1.875)), 0.0, true, false, false, 0.0, 0.0, false)
	actor.apply_runtime_model(next,true)
	if not ejecting and world.is_authority:
		actor.hp = actor.state_kernel.system_heal(actor.hp,actor.attributes.hp,float(spec.get("heal",0.25)),true)
	return true

func finish_system() -> void:
	var expired := active
	active = {}
	actor.state_kernel.end_system(false)
	if expired.has("form"): _system_visual({})
	if expired.get("type","") == "overdrive" and not expired.get("permanent",false):
		actor.velocity = Vector2.ZERO
		actor.arsenal.clear_pending(); actor.arsenal.combo = -1; actor.arsenal.charge = 0; actor.arsenal.charge_slot = -1
		actor.arsenal.secondary_charge = 0; actor.arsenal.secondary_charge_slot = -1; actor.arsenal.switch_remaining = 0
		actor.arsenal.reloads.fill(0); actor.reload_remaining = 0
		actor.visual.attack_clip = ""
		if actor.state_kernel.shutdown_overdrive(): actor.visual.state_clip = "Common_Stun"
		actor.feedback.emit(actor,"stun",{})
	actor.feedback.emit(actor,"systemEnd",_cue(expired))
func cancel_on_death() -> void:
	var restore_form := active.has("form")
	active = {}
	actor.state_kernel.end_system(true)
	detonation.clear()
	if restore_form: _system_visual({})

# Keep column order in sync with snapshot_schema.ABILITY_FIELDS.
func snapshot_columns() -> Array:
	return actor.state_kernel.skill_snapshot()
