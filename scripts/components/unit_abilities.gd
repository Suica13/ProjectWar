extends Node
var actor: WarCombatActor
var by_type: Dictionary = {}
var by_id: Dictionary = {}
var active: Dictionary:
	get: return actor.state_kernel.current_system
	set(value): actor.state_kernel.set_system_spec(value)
var flight_spec: Dictionary:
	get: return actor.state_kernel.flight_ability
	set(value): actor.state_kernel.set_flight_spec(value, actor.model.get("flight_armament", false))
var transform_spec: Dictionary:
	get: return actor.state_kernel.transform_ability
	set(value): actor.state_kernel.set_transform_spec(value)
var ejection_spec: Dictionary:
	get: return actor.state_kernel.eject_ability
var primary_system: Dictionary:
	get: return actor.state_kernel.primary_ability
var boost_system: Dictionary:
	get: return actor.state_kernel.boost_ability
var detonation: Dictionary:
	get: return actor.state_kernel.detonation_payload
	set(value): actor.state_kernel.detonation_payload = value
const EVASION_DURATION := 0.70
# Match WarUnitState.Actions.AbilityEvent. No callback for steady flight or active clocks.
enum AbilityEvent { EVADE, FLIGHT, DEAD = 4, DETONATE, DRAINED, EXPIRED }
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
	actor.state_kernel.part_damage = actor.broken_parts
	actor.state_kernel.mount_info = actor.sfs_unit
	actor.state_kernel.install_skills(actor.model.unit.get("abilities", []), by_id, by_type, actor.model,
		preload("res://scripts/core/unit_balance.gd").ACTION_HEAT)

func reset() -> void:
	active = {}
	detonation = {}
	actor.state_kernel.reset_skills()
	refresh_specs()

# A stick crossing the boost threshold is a hold, never a button tap.
func hold_stick_boost() -> void:
	actor.state_kernel.hold_stick_boost()

func boost_action_cost(amount: float) -> float:
	return actor.state_kernel.action_cost(amount)

func has_evasion_control() -> bool:
	return actor.state_kernel.can_evade()

func try_evade() -> bool:
	if not actor.state_kernel.try_evade(): return false
	_show_evade()
	return true

func _show_evade() -> void:
	actor.visual.state_clip = ""; actor.visual.attack_clip = ""; actor.visual.pose_valid = false
	actor.feedback.emit(actor, "evasion", {})

func form_blocked() -> bool:
	return actor.state_kernel.form_disabled()

func cancel_damaged_form() -> void:
	actor.state_kernel.damaged_form(actor.config)

func step(delta: float) -> void:
	actor.state_kernel.step_abilities(delta)

func _present_transform(previous: Dictionary) -> void:
	actor.feedback.emit(actor, "ability", _cue(previous))

func _dispatch_ability(_delta: float, event: int) -> void:
	match event:
		AbilityEvent.EVADE:
			_show_evade()
		AbilityEvent.FLIGHT:
			actor.feedback.emit(actor, "ability", _cue(flight_spec))
		AbilityEvent.DEAD:
			cancel_on_death()
		AbilityEvent.DETONATE:
			var payload: Dictionary = actor.state_kernel.consume_detonation()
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
	actor.state_kernel.replicate_ability(id, actor.model.has("purge_source"))

func _system_visual(spec: Dictionary) -> void:
	var base: Dictionary = Session.model(actor.config)
	var form:Dictionary=spec.get("form",{})
	var next:Dictionary=Catalog.system_model(base,form)
	var authored := ["unit","weapons","abilities","main_slots","secondary_slots","skills","loadout","boostSpeedDelta","turnSpeedDelta"].any(func(key): return form.has(key))
	var runtime: bool = authored or actor.get_meta("authored_system_form",false)
	actor.set_meta("authored_system_form",authored)
	if runtime:actor.apply_runtime_model(next)
	else:
		actor.model=next;actor.visual.model=next;actor.visual.build_model()
	actor.arsenal.compile_timings(spec)

func speed_multiplier() -> float: return actor.state_kernel.system_speed()
func attack_bonus(kind: String) -> float: return actor.state_kernel.system_bonus(kind)
func system_spec(boost_only: bool = false) -> Dictionary:
	return actor.state_kernel.display_system(boost_only)
func can_start(spec: Dictionary) -> bool:
	return actor.state_kernel.can_start_system(spec, actor.config)

func update_system(delta: float, input_allowed: bool = true) -> void:
	actor.state_kernel.step_system(delta, input_allowed)

func _launch_ability(spec: Dictionary, purge: bool) -> void:
	if purge:
		if purge_armor(spec):
			actor.feedback.emit(actor,"systemStart",_cue(spec))
		return
	actor.state_kernel.start_ability(spec, actor.get_parent().is_authority, actor.config)
	actor.feedback.emit(actor,"systemStart",_cue(spec))

func purge_armor(spec: Dictionary) -> bool:
	var ejecting: bool = spec.get("type") == "ejection"
	if not actor.state_kernel.validate_purge(spec, actor.config): return false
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
	actor.state_kernel.begin_system(spec, true, world.is_authority)
	actor.apply_runtime_model(next,true)
	actor.state_kernel.restore_purge_hp(spec, world.is_authority)
	return true

func finish_system() -> void:
	var expired := active
	actor.state_kernel.close_ability(false)
	if actor.state_kernel.interrupt_overdrive(expired):
		actor.arsenal.reloads.fill(0)
		actor.visual.attack_clip = ""
		if actor.state_kernel.shutdown_overdrive(): actor.visual.state_clip = "Common_Stun"
		actor.feedback.emit(actor,"stun",{})
	actor.feedback.emit(actor,"systemEnd",_cue(expired))
func cancel_on_death() -> void:
	actor.state_kernel.close_ability(true)

# Keep column order in sync with snapshot_schema.ABILITY_FIELDS.
func snapshot_columns() -> Array:
	return actor.state_kernel.skill_snapshot()
