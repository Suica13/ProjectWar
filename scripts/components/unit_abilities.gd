extends Node
var actor: WarCombatActor
var by_type: Dictionary = {}
var by_id: Dictionary = {}
var active: Dictionary = {}
var flight_spec: Dictionary = {}
var transform_spec: Dictionary = {}
var ejection_spec: Dictionary = {}
var primary_system: Dictionary = {}
var boost_system: Dictionary = {}
var runtime_mechanics := false
var age := 0.0
var charging_id := ""
var detonation_remaining := -1.0
var detonation: Dictionary = {}
var remaining := 0.0
var cooldown := 0.0
var charge := 0.0
var held := false
var flight_held := false
var transform_held := false
var flying := false
var transformed := false
const EVASION_DURATION := 0.70
var evasion := 0.0
# Local input guard. Reconciliation can replace the replicated animation timer.
var evade_until := -1.0
var evade_direction := Vector2.RIGHT
var last_boost_tap := -10.0
var boost_held := false
var form_cooldown := 0.0
func evasion_rotation(extrapolation: float = 0.0) -> float:
	if evasion <= 0 or actor.hp <= 0: return 0.0
	var progress := clampf(1.0 - (evasion - extrapolation) / EVASION_DURATION, 0.0, 1.0)
	return TAU * (1.0 - pow(1.0-progress, 2.0))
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
	runtime_mechanics = not ejection_spec.is_empty() or not primary_system.is_empty() or not boost_system.is_empty() or not flight_spec.is_empty() or not transform_spec.is_empty() or has_passive("emergency_evasion")
	if not active.is_empty():by_id[active.id]=active

func reset() -> void:
	evade_until = -1.0
	active={}
	refresh_specs()
	active = {}; age = 0; charging_id = ""; detonation_remaining = -1; detonation = {}; remaining = 0; cooldown = 0; charge = 0; held = false
	flying = false; transformed = false; evasion = 0; boost_held = false; last_boost_tap = -10; flight_held = false; transform_held = false; form_cooldown = 0
# A stick crossing the boost threshold is a hold, never a button tap.
func hold_stick_boost() -> void:
	boost_held = true
	last_boost_tap = -10.0

func boost_action_cost(amount: float) -> float:
	if actor.burn_remaining > 0: amount *= 1.25
	return amount * float(active.get("boostConsumptionMultiplier", 1.0)) if active.get("type", "") == "fullboost" else amount

func has_evasion_control() -> bool:
	return actor.sfs_unit.is_empty() and has_passive("emergency_evasion")

func try_evade() -> bool:
	if actor.hp <= 0 or actor.entry_remaining > 0 or actor.sim_time < evade_until or evasion > 0 or actor.boost_exhausted or not has_evasion_control() or actor.arsenal.action_locked(): return false
	var capacity := actor.motor.boost_capacity
	var cost := preload("res://scripts/core/unit_balance.gd").ACTION_HEAT
	if capacity <= 0: return false
	evade_until = actor.sim_time + EVASION_DURATION
	last_boost_tap = -10.0
	evasion = EVASION_DURATION; evade_direction = actor.order_move.normalized() if actor.order_move.length_squared() > 0.01 else Vector2.from_angle(actor.facing)
	actor.boost_heat = minf(capacity, actor.boost_heat + cost)
	actor.boost_exhausted = actor.boost_heat >= capacity
	actor.boosting = false
	actor.motor.boost_impulse_pending = false
	actor.dp = 0; actor.stun_remaining = 0; actor.arsenal.jobs.clear(); actor.arsenal.combo = -1
	actor.health.dp_delay = 0; actor.health.knocked_down = false
	actor.visual.state_clip = ""; actor.visual.attack_clip = ""; actor.visual.pose_valid = false
	actor.feedback.emit(actor, "evasion", {})
	return true
func form_blocked() -> bool:
	return not actor.sfs_unit.is_empty() or not actor.broken_parts.is_empty() or actor.emergency_return_remaining >= 0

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
	if cooldown != 0 or form_cooldown != 0 or evasion != 0:
		if actor.state_kernel != null:
			var clocks: PackedFloat64Array = actor.state_kernel.cooldowns(delta, cooldown, form_cooldown, evasion)
			cooldown = clocks[0]
			form_cooldown = clocks[1]
			evasion = clocks[2]
		else:
			cooldown = maxf(0, cooldown - delta); form_cooldown = maxf(0, form_cooldown - delta)
			evasion = maxf(0, evasion - delta)
	if not runtime_mechanics and active.is_empty() and detonation_remaining < 0 and not flying and not transformed: return
	if actor.order_boost and not boost_held and actor.sim_time >= evade_until and not actor.arsenal.action_locked():
		if (actor.is_player or actor.owner_peer > 0) and actor.hp > 0 and evasion <= 0 and actor.sim_time - last_boost_tap <= 0.3 and has_passive("emergency_evasion") and not actor.boost_exhausted:
			try_evade()
		else:
			last_boost_tap = actor.sim_time
	boost_held = actor.order_boost
	# Passive-only units need edge detection for evasion, not the full active
	# system + form controller. Still consume releases and in-flight effects.
	if actor.hp > 0 and active.is_empty() and detonation_remaining < 0 and not held and charge == 0 and charging_id.is_empty() and not actor.order_system and not actor.order_boost_system and not (actor.order_transform and not ejection_spec.is_empty()):
		if not flying and not flight_held and not transform_held and not actor.order_flight and not actor.order_transform: return
	else:
		update_system(delta)
	if actor.hp <= 0: return
	if actor.stun_remaining > 0: charge = 0; flying = false; return
	if actor.arsenal.action_locked(): charge = 0; return
	if form_blocked():
		flight_held = actor.order_flight
		transform_held = actor.order_transform
		return
	var flight := flight_spec
	if actor.in_space:
		flying = false
		if actor.order_flight and not flight_held and not flight.is_empty() and form_cooldown == 0 and actor.model.get("flight_armament", false) and not actor.arsenal.attacking():
			transformed = not transformed
			actor.change_form(transformed)
			form_cooldown = float(flight.get("cooldown", 0.5))
	elif actor.order_flight and not flight_held and not flight.is_empty() and form_cooldown == 0 and not actor.boost_exhausted:
		flying = not flying; form_cooldown = float(flight.get("cooldown", 0.5)); actor.feedback.emit(actor, "ability", _cue(flight))
	flight_held = actor.order_flight
	if flying:
		actor.boost_heat += boost_action_cost(float(flight.get("heatPerSecond", 12))) * delta
		if actor.boost_exhausted: flying = false
	var transform := transform_spec
	if actor.order_transform and not transform_held and not transform.is_empty() and form_cooldown == 0 and not actor.arsenal.attacking():
		transformed = not transformed
		actor.change_form(transformed)
		form_cooldown = float(transform.get("cooldown", 0.5)); actor.feedback.emit(actor, "ability", _cue(transform))
	transform_held = actor.order_transform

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
	if spec.get("id","") == "EXAM" and actor.broken_parts.has("head"): return false
	if spec.get("type","") in ["armor_purge","ejection"] and (not actor.sfs_unit.is_empty() or actor.emergency_return_remaining >= 0 or actor.tackle_remaining > 0 or evasion > 0 or not actor.clash.is_empty()): return false
	if spec.get("permanent",false) and actor.config.get("authored_form","")==spec.get("id",""):return false
	if spec.is_empty(): return false
	if actor.state_kernel != null:
		return actor.state_kernel.system_available(spec.get("type") == "ejection", not active.is_empty(),
			active.get("type") == "fullboost", cooldown, actor.hp, actor.attributes.hp * float(spec.get("minHp", 0)),
			actor.stun_remaining, actor.entry_remaining, actor.arsenal.action_locked(), actor.arsenal.melee_active(),
			not actor.arsenal.jobs.is_empty())
	# GP01Fb can abandon its hull even during full boost or its cooldown.
	var available := active.is_empty() and cooldown <= 0
	if spec.get("type") == "ejection": available = active.is_empty() or active.get("type") == "fullboost"
	return not spec.is_empty() and available and actor.hp > actor.attributes.hp*float(spec.get("minHp",0)) and actor.stun_remaining <= 0 and actor.entry_remaining <= 0 and not actor.arsenal.action_locked() and not actor.arsenal.melee_active() and actor.arsenal.jobs.is_empty()
func update_system(delta: float, input_allowed: bool = true) -> void:
	if actor.hp <= 0: cancel_on_death(); return
	if detonation_remaining >= 0:
		detonation_remaining = maxf(0,detonation_remaining-delta)
		if detonation_remaining == 0 and actor.get_parent().is_authority:
			var payload := detonation.duplicate(true)
			detonation_remaining = -1; detonation.clear()
			actor.invulnerable = 0
			actor.feedback.emit(actor,"selfDestruct",payload)
			actor.die(actor); return
	if not active.is_empty():
		if actor.state_kernel != null:
			var status: PackedFloat64Array = actor.state_kernel.tick_system(delta, age, remaining,
				actor.hp, actor.attributes.hp, float(active.get("hpDrain", 0)), float(active.get("stopHp", 0.1)),
				active.type == "overboost", active.type == "overdrive", active.id == "EXAM" and actor.broken_parts.has("head"),
				actor.get_parent().is_authority)
			age = status[0]
			remaining = status[1]
			actor.hp = status[2]
			if actor.hp <= 0: actor.die(null); return
			if status[3] != 0: finish_system()
		else:
			age += delta; remaining = maxf(0,remaining-delta)
			var drain := float(active.get("hpDrain",0))
			if drain > 0 and actor.get_parent().is_authority:
				actor.hp = maxf(0 if active.type == "overboost" else actor.attributes.hp*float(active.get("stopHp",0.1)),actor.hp-actor.attributes.hp*drain*delta)
				if actor.hp <= 0: actor.die(null); return
			if remaining <= 0 or active.type == "overdrive" and actor.hp <= actor.attributes.hp*0.1 or active.id == "EXAM" and actor.broken_parts.has("head"): finish_system()
	var ejecting := actor.order_transform and not ejection_spec.is_empty()
	var holding: bool = ejecting or actor.order_system or actor.order_boost_system
	if not holding: charge = 0; held = false; charging_id = ""; return
	var spec := ejection_spec if ejecting else system_spec(actor.order_boost_system)
	if not input_allowed or (held and not ejecting) or not can_start(spec): charge = 0; charging_id = ""; return
	if actor.state_kernel != null:
		var charged: PackedFloat64Array = actor.state_kernel.system_input(delta, charge,
			float(spec.get("chargeSeconds", 1.0)), charging_id != str(spec.id))
		charging_id = str(spec.id)
		charge = charged[0]
		if charged[1] == 0: return
	else:
		if charging_id != str(spec.id): charge = 0; charging_id = str(spec.id)
		charge = minf(1,charge+delta/maxf(0.01,float(spec.get("chargeSeconds",1.0))))
		if charge < 1-0.000001: return
	if spec.type in ["armor_purge","ejection"]:
		if purge_armor(spec):
			actor.feedback.emit(actor,"systemStart",_cue(spec))
		return
	active = spec; age = 0; remaining = float(spec.get("duration",60)); cooldown = remaining+float(spec.get("cooldown",30))

	if float(spec.get("heal",0)) > 0 and actor.get_parent().is_authority: actor.hp = minf(actor.attributes.hp,actor.hp+actor.attributes.hp*float(spec.heal))
	if spec.type == "overboost": actor.boost_heat = 0; actor.boost_exhausted = false
	if spec.has("selfDestruct"):
		detonation_remaining = remaining; detonation = spec.selfDestruct.duplicate(true)
	actor.arsenal.charge = 0; actor.arsenal.charge_slot = -1; actor.arsenal.secondary_charge = 0; actor.arsenal.secondary_charge_slot = -1
	actor.guarding = false; held = true; charge = 0; charging_id = ""
	if spec.get("permanent",false):actor.config["authored_form"]=str(spec.id)
	if spec.has("form"): _system_visual(spec)
	actor.feedback.emit(actor,"systemStart",_cue(spec))

func purge_armor(spec: Dictionary) -> bool:
	var ejecting: bool = spec.get("type") == "ejection"
	if actor.hp <= 0: return false
	if ejecting:
		if ejection_spec.is_empty() or actor.config.get("authored_form","") not in ["","armor_purge"]: return false
	elif actor.config.has("authored_form") or spec.get("type") != "armor_purge": return false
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
	age = 0.0
	remaining = float(spec.get("duration",1.875))
	cooldown = 0.0
	charging_id = ""
	charge = 0.0
	held = true
	actor.apply_runtime_model(next,true)
	if not ejecting and world.is_authority:
		var recovery := clampf(float(spec.get("heal",0.25)),0.0,1.0)
		actor.hp = minf(actor.attributes.hp,actor.hp + actor.attributes.hp * recovery)
	return true

func finish_system() -> void:
	var expired := active
	active = {}; remaining = 0
	if charging_id != "ejection":
		charge = 0; charging_id = ""
	if expired.has("form"): _system_visual({})
	if expired.get("type","") == "overdrive" and not expired.get("permanent",false):
		actor.velocity = Vector2.ZERO; actor.boosting = false; actor.guarding = false
		actor.arsenal.jobs.clear(); actor.arsenal.combo = -1; actor.arsenal.charge = 0; actor.arsenal.charge_slot = -1
		actor.arsenal.secondary_charge = 0; actor.arsenal.secondary_charge_slot = -1; actor.arsenal.switch_remaining = 0
		actor.arsenal.reloads.fill(0); actor.reload_remaining = 0
		actor.visual.attack_clip = ""
		if not actor.health.knocked_down:
			actor.stun_remaining = maxf(actor.stun_remaining,1); actor.visual.state_clip = "Common_Stun"
		actor.feedback.emit(actor,"stun",{})
	actor.feedback.emit(actor,"systemEnd",_cue(expired))
func cancel_on_death() -> void:
	var restore_form := active.has("form")
	active = {}; remaining = 0; charge = 0; charging_id = ""; detonation_remaining = -1; detonation.clear(); flying = false
	if restore_form: _system_visual({})

# Keep column order in sync with snapshot_schema.ABILITY_FIELDS.
func snapshot_columns() -> Array:
	return [age,
		remaining,
		cooldown,
		charge,
		charging_id,
		detonation_remaining,
		flying,
		transformed,
		evasion]
