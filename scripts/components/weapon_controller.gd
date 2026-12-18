extends Node
var actor: WarCombatActor
var reserves: Array = []
var capacities := PackedInt32Array()
var simulated_slots := PackedInt32Array()
var lock_seconds := PackedFloat32Array()
var lock_candidates: Array[WarCombatActor] = []
var active_weapons: Array[Dictionary] = []
var supply_elapsed := 0.0
var supply_remainders: Dictionary = {}
var empty_notified: Array = []
var lock_targets: Array = []
var lock_progress: Array = []
var switch_remaining := 0.0
var heat_specs: Array = []
var weapon_ready: Array = []
var reloads: Array = []
var heats: Array = []
var locked: Array = []
var barrels: Array = []
var jobs: Array = []
var primary_held := false
var secondary_held := false
var secondary_charge := 0.0
var secondary_charge_slot := -1
var charge := 0.0
var charge_slot := -1
var combo := -1
var combo_slot := -1
var combo_age := 0.0
var combo_buffered := false
var melee_payload: Dictionary = {}
var serial := 0
var special_stage: Dictionary = {}
var counter_stance := false
var artillery_slot := -1
var artillery_age := 0.0
var channel_remaining := 0.0
var channel_target := Vector2.ZERO

func reset() -> void:
	var count: int = actor.model.weapons.size()
	weapon_ready = []; reloads = []; heats = []; locked = []; barrels = []; actor.ammo = []; heat_specs = []; reserves = []; empty_notified = []; supply_elapsed = 0.0; supply_remainders.clear()
	capacities.resize(count); lock_seconds.resize(count)
	active_weapons.assign(actor.model.weapons)
	simulated_slots.clear()
	for slot in actor.model.main_slots + actor.model.secondary_slots:
		activate_slot(int(slot))
	for index in range(count):
		var w := weapon(index)
		if beam_reserve_limit(w) > 0 and not w.get("heat") is Dictionary:
			var spec: Dictionary = w.get("parameters", {})
			w.heat = {"perShot":float(spec.get("heat",30)),"recovery":float(spec.get("recovery",7.5)),"overheatRecovery":float(spec.get("overheatedRecovery",10))}
		capacities[index] = magazine_capacity(w)
		lock_seconds[index] = float(weapon(index).get("lockSeconds", 0))
		weapon_ready.append(0.0); reloads.append(0.0); heats.append(0.0); locked.append(false); barrels.append(0)
		actor.ammo.append(0 if weapon(index).get("heat") is Dictionary else capacity(index)); reserves.append(reserve_capacity(index)); empty_notified.append(false)
		weapon(index)["locksActions"] = bool(weapon(index).get("locksActions", weapon(index).has("mortar")))
		heat_specs.append(weapon(index).get("heat"))
	switch_remaining = 0; channel_remaining = 0; artillery_slot = -1; artillery_age = 0
	lock_targets.resize(count); lock_targets.fill(null); lock_progress.resize(count); lock_progress.fill(0.0)
	secondary_charge = 0; secondary_charge_slot = -1
	jobs.clear(); special_stage = {}; counter_stance = false; combo = -1; charge = 0; charge_slot = -1; primary_held = false; secondary_held = false
	combo_slot = -1; combo_age = 0; combo_buffered = false; melee_payload = {}; channel_target = Vector2.ZERO

func weapon(index: int) -> Dictionary:
	return active_weapons[clampi(index, 0, active_weapons.size()-1)] if not active_weapons.is_empty() else actor.model.weapons[clampi(index, 0, actor.model.weapons.size()-1)]
func capacity(index: int) -> int:
	return capacities[clampi(index, 0, capacities.size() - 1)] if not capacities.is_empty() else magazine_capacity(weapon(index))
static func magazine_capacity(w: Dictionary) -> int:
	if w.get("type", "") == "melee" or w.get("id", "") == "none": return 0
	if w.has("ammoCapacity"):return maxi(1,int(w.ammoCapacity))
	if w.get("category", "") == "sniper" or str(w.get("template", "")).begins_with("sniper_"):
		return 15 if w.get("type", "") == "beam" else 5
	var beam_magazines := {"beam_gun_single":40,"beam_spray":40,"beam_spray_gun":40,"beam_shotgun":15,"beam_rifle_single":25,"beam_rifle_charge":25}
	if beam_magazines.has(w.get("template", "")): return beam_magazines[w.template]
	return maxi(1, int(w.get("ammoCapacity", w.get("tuning", {}).get("magazine", 0))) if int(w.get("tuning", {}).get("magazine", 0)) > 0 or w.has("ammoCapacity") else maxi(10, int(w.get("mortar", w.get("volley", w.get("burst", {}))).get("count", 1))))
func melee_active() -> bool:
	return combo >= 0
func attacking() -> bool:
	return melee_active() or not jobs.is_empty() or charge_slot >= 0 or secondary_charge_slot >= 0
func channeling() -> bool:
	if channel_remaining > 0: return true
	for job in jobs:
		if job.payload.get("locksActions", false): return true
	return false
func action_locked() -> bool:
	return channeling() or not special_stage.is_empty() or not actor.clash.is_empty()
func switch_to(index: int) -> void:
	if action_locked() or actor.stun_remaining > 0: return
	if index == actor.slot or index < 0 or index >= weapon_ready.size() or melee_active(): return
	if weapon(index).get("disabled", false) or weapon(index).get("placeholder", false): return
	counter_stance = false
	actor.slot = index
	actor.visual.attack_clip = ""; actor.visual.attack_time = 0; actor.visual.attack_rate = 1
	actor.visual.pose_valid = false
	activate_slot(index)
	switch_remaining = float(weapon(index).get("tuning", {}).get("switchTime", 0.2))
	weapon_ready[index] = maxf(weapon_ready[index], switch_remaining)
	charge = 0; charge_slot = -1
	lock_targets[index] = null; lock_progress[index] = 0.0
	actor.feedback.emit(actor, "switchMelee" if weapon(index).get("type", "") == "melee" else "switchRanged", {})

func reload_weapon(index: int = -1) -> void:
	if action_locked(): return
	if index < 0: index = actor.slot
	activate_slot(index)
	var w := weapon(index)
	if w.get("heat") is Dictionary: return
	if capacity(index) <= 0 or actor.ammo[index] >= capacity(index) or reloads[index] > 0: return
	if reserves[index] <= 0: return
	reloads[index] = 1.0 if w.get("parameters", {}).get("kind", "") == "head_vulcan" else maxf(0.1, float(w.tuning.get("reload", 2)))
	actor.feedback.emit(actor, "reloadStart", {"slot":index})

func interrupt_artillery() -> void:
	if artillery_slot < 0: return
	artillery_slot = -1; artillery_age = 0; channel_remaining = 0; jobs.clear()
	actor.visual.attack_clip = ""; actor.visual.pose_valid = false

func step(delta: float) -> void:
	if not actor.clash.is_empty():
		primary_held = actor.order_fire; secondary_held = actor.order_secondary
		return
	switch_remaining = maxf(0, switch_remaining - delta)
	if artillery_slot >= 0:
		artillery_age += delta
		if artillery_age >= float(weapon(artillery_slot).mortar.channel) or actor.hp <= 0 or actor.stun_remaining > 0:
			artillery_slot = -1; actor.visual.attack_clip = ""; actor.visual.pose_valid = false
	channel_remaining = maxf(0, channel_remaining - delta)
	if lock_seconds[actor.slot] > 0: _update_lock(actor.slot, delta)
	if actor.secondary_slot >= 0 and lock_seconds[actor.secondary_slot] > 0: _update_lock(actor.secondary_slot, delta)
	step_timers_script(delta)
	if actor.stun_remaining > 0:
		jobs.clear(); channel_remaining = 0; combo = -1; charge_slot = -1; charge = 0; secondary_charge = 0; secondary_charge_slot = -1; special_stage = {}; counter_stance = false
	else:
		if melee_active(): _step_melee(delta)
		for index in range(jobs.size() - 1, -1, -1):
			jobs[index].remaining -= delta
			if jobs[index].remaining <= 0:
				_emit(jobs[index].slot, jobs[index].payload)
				jobs.remove_at(index)
		for slot_index in simulated_slots:
			if actor.ammo[slot_index] <= 0 and reserves[slot_index] > 0 and capacity(slot_index) > 0 and not weapon(slot_index).get("heat") is Dictionary:
				reload_weapon(slot_index)
		if actor.order_fire or primary_held or charge_slot >= 0:
			var w := weapon(actor.slot)
			var charge_time := float(w.get("chargeSeconds", 0))
			if charge_time > 0:
				if actor.order_fire and weapon_ready[actor.slot] <= 0 and not actor.guarding and not locked[actor.slot] and reloads[actor.slot] <= 0 and (actor.ammo[actor.slot] > 0 or w.get("heat") is Dictionary and reserves[actor.slot] > 0):
					if charge_slot < 0: actor.feedback.emit(actor, "chargeStart", {"slot":actor.slot})
					charge_slot = actor.slot; charge += delta
					if charge >= charge_time and charge - delta < charge_time: actor.feedback.emit(actor, "chargeReady", {"slot":actor.slot})
				elif not actor.order_fire and charge_slot >= 0:
					trigger(charge_slot, charge >= charge_time)
					charge_slot = -1; charge = 0
			elif actor.order_fire and (not primary_held or weapon_ready[actor.slot] <= 0 and w.get("combos", []).is_empty() and preload("res://scripts/core/launcher_rules.gd").repeats(w)):
				if melee_active():
					if not primary_held: combo_buffered = true
				else: trigger(actor.slot)
		if actor.secondary_slot >= 0 and (actor.order_secondary or secondary_held or secondary_charge_slot >= 0):
			var secondary := weapon(actor.secondary_slot)
			var seconds := float(secondary.get("chargeSeconds", 0))
			if seconds > 0:
				if actor.order_secondary and weapon_ready[actor.secondary_slot] <= 0 and not actor.guarding and not locked[actor.secondary_slot] and reloads[actor.secondary_slot] <= 0 and (actor.ammo[actor.secondary_slot] > 0 or secondary.get("heat") is Dictionary and reserves[actor.secondary_slot] > 0):
					if secondary_charge_slot < 0: actor.feedback.emit(actor, "chargeStart", {"slot":actor.secondary_slot})
					secondary_charge_slot = actor.secondary_slot; secondary_charge += delta
					if secondary_charge >= seconds and secondary_charge - delta < seconds: actor.feedback.emit(actor, "chargeReady", {"slot":actor.secondary_slot})
				elif not actor.order_secondary and secondary_charge_slot >= 0:
					trigger(secondary_charge_slot, secondary_charge >= seconds); secondary_charge_slot = -1; secondary_charge = 0
			elif actor.order_secondary and (not secondary_held or weapon_ready[actor.secondary_slot] <= 0 and preload("res://scripts/core/launcher_rules.gd").repeats(secondary,true)): trigger(actor.secondary_slot)
	primary_held = actor.order_fire
	secondary_held = actor.order_secondary
	actor.cooldown = weapon_ready[actor.slot]
	actor.reload_remaining = reloads[actor.slot]
	actor.heat = heats[actor.slot]
	actor.overheated = locked[actor.slot]
	actor.burst_left = jobs.size()
	actor.visual.weapon_slot = combo_slot if melee_active() else actor.slot

func trigger(index: int, charged: bool = false) -> bool:
	activate_slot(index)
	if action_locked(): return false
	var w := weapon(index)
	if actor.hp <= 0 or actor.stun_remaining > 0 or actor.guarding or channel_remaining > 0 or weapon_ready[index] > 0 or reloads[index] > 0 or locked[index]: return false
	if w.get("disabled", false) or w.get("placeholder", false) or w.id == "none": return false
	if capacity(index) > 0 and actor.ammo[index] <= 0 and not (w.get("heat") is Dictionary and reserves[index] > 0):
		reload_weapon(index)
		if not empty_notified[index]: actor.feedback.emit(actor, "empty", {}); empty_notified[index] = true
		return false
	if w.get("counter", {}).get("enabled", false) and w.get("counter", {}).get("active", false):
		counter_stance = true; actor.visual.state_clip = "Common_Guard_A_L"; return true
	if not w.get("combos", []).is_empty():
		_begin_melee(index, 0); return true
	for part in w.get("requiredParts", []):
		if actor.broken_parts.has(part): return false
	# Per-shot keys live on the payload. Only copy nested specs that we edit.
	# Charged weapons already clone their full payload in charged_weapon().
	var shot := w.duplicate()
	shot["guidance_target"] = guided_target(index)
	if w.has("mortar"):
		artillery_slot = index; artillery_age = 0
		actor.facing = actor.position.direction_to(actor.order_target).angle()
		actor.order_aim = Vector2.from_angle(actor.facing)
		channel_remaining = float(w.mortar.get("channel", 3)) if w.get("locksActions", false) else 0.0; channel_target = actor.order_target
		shot["runtime_ground_target"] = channel_target
	channel_remaining = maxf(channel_remaining, float(w.get("stopToFireDuration", 0)))
	if charged:
		shot = preload("res://scripts/core/developer_weapon_rules.gd").charged_weapon(shot)
	if actor.order_scoped and shot.get("projectile", {}).has("scopedSpreadAngle"):
		if not charged: shot.projectile = shot.projectile.duplicate()
		shot.projectile.spreadAngle = float(shot.projectile.scopedSpreadAngle)
	var burst: Dictionary = w.get("mortar", w.get("volley", w.get("burst", {"count": 1, "interval": 0})))
	var count := maxi(1, int(burst.get("count", 1)))
	var interval := float(burst.get("interval", 0.1))
	var windup := float(w.get("tuning", {}).get("windup", 0))
	for number in range(count):
		var offset := number * interval
		if burst.has("schedule") and number < burst.schedule.size(): offset = float(burst.schedule[number].get("time", offset))
		jobs.append({"remaining": windup + offset, "slot": index, "payload": shot})
	weapon_ready[index] = maxf(float(w.get("tuning", {}).get("interval", 0.5)), windup + (count - 1) * interval + float(w.get("burstRecovery", 0.05)))
	weapon_ready[index] = maxf(weapon_ready[index], channel_remaining)
	var clip = shot.get("clip")
	if clip is String and not clip.is_empty(): actor.visual.play_attack(clip)
	return true

func _emit(index: int, payload: Dictionary) -> void:
	if actor.hp <= 0 or actor.guarding or locked[index]: return
	actor.invulnerable = 0
	if capacity(index) > 0:
		if actor.ammo[index] > 0: actor.ammo[index] -= 1
		elif payload.get("heat") is Dictionary and reserves[index] > 0: reserves[index] -= 1
		else: return
	var heat = payload.get("heat")
	if heat is Dictionary:
		heats[index] += float(heat.get("perShot", 30))
		if heats[index] >= 100: heats[index] = 100; locked[index] = true
	var origin: Vector2 = actor.visual.muzzle_position(index, barrels[index])
	var angle: float = actor.facing
	var muzzle: Dictionary = payload.get("muzzle", {})
	if muzzle.has("mounts") and not muzzle.mounts.is_empty(): muzzle = muzzle.mounts[barrels[index] % muzzle.mounts.size()]
	angle += float(actor.turret_angles.get(muzzle.get("bone", ""), 0))
	barrels[index] += 1
	payload["runtime_slot"] = index
	actor.fired.emit(actor, origin, Vector2.from_angle(angle), payload)
	if actor.ammo[index] == 0 and not payload.get("heat") is Dictionary: reload_weapon(index)

func _begin_melee(index: int, number: int) -> void:
	actor.invulnerable = 0
	var w := weapon(index)
	special_stage = {}
	combo = number; combo_slot = index; combo_age = 0; combo_buffered = false; serial += 1
	var stage: Dictionary = w.combos[number]
	melee_payload = w.duplicate()
	melee_payload.damageComponents = preload("res://scripts/core/developer_weapon_rules.gd").stage_components(stage,w).duplicate(true)
	melee_payload["melee_stage"] = stage
	melee_payload["hit_ids"] = {}
	melee_payload["attack_id"] = serial
	var lunge: bool = number == 0 and actor.boosting and not w.get("actionWeapon", false)
	melee_payload["boost_lunge"] = lunge
	if lunge:
		actor.boost_heat = minf(actor.motor.boost_capacity, actor.boost_heat + float(w.get("boostLungeHeat", 10)))
		if actor.boost_heat >= actor.motor.boost_capacity and not actor.abilities.active.get("type", "") in ["overboost", "fullboost"]:
			actor.boost_exhausted = true; actor.boosting = false; actor.motor.boost_cooldown = 0.1
	actor.visual.attack_rate = float(stage.get("playbackRate", 1))
	actor.visual.play_attack(stage.get("clip", w.get("clip", "Common_Melee_A")))
	actor.feedback.emit(actor, "meleeSwing", {"effects": stage.get("swingEffects", []), "weapon": w})

func _step_melee(delta: float) -> void:
	if not melee_active(): return
	actor.invulnerable = 0
	combo_age += delta
	var w := weapon(combo_slot)
	var stage: Dictionary = special_stage if not special_stage.is_empty() else w.combos[combo]
	if combo_age >= float(stage.get("hitStart", 0.24)) and combo_age <= float(stage.get("hitEnd", 0.44)):
		actor.fired.emit(actor, actor.position, Vector2.from_angle(actor.facing), melee_payload)
	var duration := float(stage.get("animationDuration", 1.2))
	if special_stage.is_empty() and combo_buffered and combo + 1 < w.combos.size() and combo_age >= float(stage.get("hitEnd", 0.4)) + 0.08:
		_begin_melee(combo_slot, combo + 1)
	elif combo_age >= duration:
		weapon_ready[combo_slot] = float(w.get("recovery", w.get("tuning", {}).get("interval", 0.75)))
		combo = -1
		special_stage = {}
		actor.visual.attack_rate = 1

func begin_special(index: int, stage: Dictionary, target, damage_multiplier: float, dp_multiplier: float) -> void:
	actor.invulnerable = 0
	stage=stage.duplicate(true)
	if actor.model.unit.get("counterMode","weapon_f")=="push":stage.clip="Common_Push_A"
	combo = 0; combo_slot = index; combo_age = 0; combo_buffered = false; serial += 1
	special_stage = stage; counter_stance = false
	var source: Dictionary = weapon(index)
	for raw in actor.model.main_slots:
		if weapon(int(raw)).get("type", "") == "melee": source = weapon(int(raw)); break
	melee_payload = weapon(index).duplicate(true)
	melee_payload["melee_stage"] = stage; melee_payload["hit_ids"] = {}; melee_payload["special_finisher"] = true; melee_payload["attack_id"] = serial
	var components := {}
	var stage_damage:Dictionary=preload("res://scripts/core/developer_weapon_rules.gd").stage_components(stage,source)
	for key in stage_damage: components[key] = float(stage_damage[key]) * damage_multiplier
	melee_payload.damageComponents = components
	melee_payload["damageProfile"] = {"direct": {"dp": float(stage.get("dpDamage",source.get("nativePayload", {}).get("DpDamage", 0))) * dp_multiplier}}
	actor.visual.attack_rate = float(stage.get("playbackRate", 1)); actor.visual.play_attack(str(stage.get("clip", "Common_Melee_F")))
	actor.feedback.emit(actor, "meleeSwing", {"effects": stage.get("swingEffects", []), "weapon": source})

func boost_lunge_multiplier() -> float:
	if not melee_active() or not special_stage.is_empty() or not melee_payload.get("boost_lunge", false): return 1.0
	var w := weapon(combo_slot)
	var stage := current_stage()
	var end := float(w.get("meleeMotion", {}).get("lungeDuration", minf(float(stage.get("additionalMovementEnd", 0.24)), float(stage.get("hitStart", 0.24)))))
	return 1.0 + float(w.get("boostLungeSpeedPercent", 50)) / 100.0 if combo_age < end else 1.0

func lunge_velocity() -> Vector2:
	if not melee_active(): return Vector2.ZERO
	var stage: Dictionary = special_stage if not special_stage.is_empty() else weapon(combo_slot).combos[combo]
	var start := float(stage.get("additionalMovementStart", 0))
	var end := float(stage.get("additionalMovementEnd", 0))
	if combo_age < start or combo_age >= end or end <= start: return Vector2.ZERO
	var distance := float(stage.get("additionalMovementBaseDistance", 0)) * 26
	return Vector2.from_angle(actor.facing + deg_to_rad(float(stage.get("additionalMovementDirection", 0)))) * distance / (end - start)

func current_stage() -> Dictionary:
	return special_stage if not special_stage.is_empty() else (weapon(combo_slot).combos[combo] if melee_active() else {})

func _update_lock(index: int, delta: float) -> void:
	var duration := float(lock_seconds[index])
	if duration <= 0: return
	var w := weapon(index)
	if actor.guarding or actor.stun_remaining > 0 or reloads[index] > 0 or index == actor.slot and switch_remaining > 0:
		lock_targets[index] = null; lock_progress[index] = 0.0; return
	var world = actor.get_parent()
	if not "spatial" in world: return
	var point: Vector2 = actor.order_target
	var radius := 110.0 / maxf(0.1, actor.order_zoom)
	var best := INF
	var target = null
	world.spatial.query_into(lock_candidates, point, radius)
	for other in lock_candidates:
		if other.team == actor.team: continue
		if not actor.is_player and actor.owner_peer==0 and actor.position.distance_to(other.position) > float(w.tuning.get("range", 1500)): continue
		if not world.line_clear(actor.position, other.position): continue
		var distance: float = point.distance_squared_to(other.position)
		if distance < best: target = other; best = distance
	if target != lock_targets[index]: lock_progress[index] = 0.0
	lock_targets[index] = target
	if target == null: lock_progress[index] = 0.0; return
	var previous := float(lock_progress[index])
	lock_progress[index] = minf(1, previous + delta / duration)
	if previous < 1 and lock_progress[index] >= 1: actor.feedback.emit(actor, "missileLockReady", {})

func guided_target(index: int):
	if index < 0 or index >= lock_progress.size() or lock_progress[index] < 1: return null
	return lock_targets[index]

func cycle_secondary() -> void:
	if action_locked() or actor.stun_remaining > 0: return
	var choices: Array = actor.model.secondary_slots
	if choices.size() < 2: return
	var next := (choices.find(actor.secondary_slot) + 1) % choices.size()
	actor.secondary_slot = int(choices[next]); secondary_charge = 0; secondary_charge_slot = -1
	jobs = jobs.filter(func(job): return int(job.slot) == actor.slot)
	weapon_ready[actor.secondary_slot] = maxf(0.1, weapon_ready[actor.secondary_slot])
	lock_targets[actor.secondary_slot] = null; lock_progress[actor.secondary_slot] = 0.0
	actor.feedback.emit(actor, "switchRanged", {})

func request_artillery(index: int, target: Vector2) -> bool:
	if index < 0 or index >= actor.weapon_ids.size(): return false
	var w := weapon(index)
	if not w.has("mortar") or not (index in actor.model.main_slots or index in actor.model.secondary_slots): return false
	if not target.is_finite() or target.x < 0 or target.y < 0 or target.x > Session.city.width or target.y > Session.city.height or actor.position.distance_to(target) > float(w.mortar.range): return false
	actor.order_target = target
	return trigger(index)

static func beam_reserve_limit(w: Dictionary) -> int:
	if w.get("type", "") != "beam": return 0
	if w.get("category", "") == "sniper" or str(w.get("template", "")).begins_with("sniper_"): return 15
	return int({"beam_rifle_single":25,"beam_rifle_charge":25,"beam_gun_single":40,"beam_spray":40,"beam_spray_gun":40}.get(w.get("template", ""),0))

static func initial_reserve(w: Dictionary) -> int:
	if w.has("reserveAmmo"): return maxi(0,int(w.reserveAmmo))
	var limit := beam_reserve_limit(w)
	if limit > 0: return limit
	if w.get("heat") is Dictionary: return magazine_capacity(w)
	return magazine_capacity(w) * (3 if w.has("mortar") else 5)

func reserve_capacity(index: int) -> int:
	return initial_reserve(weapon(index))

func resupply(delta: float) -> void:
	supply_elapsed += delta
	var rounds := int(floor((supply_elapsed + 0.000001) / 5.0))
	if rounds <= 0: return
	supply_elapsed = maxf(0, supply_elapsed - rounds * 5.0)
	for index in range(reserves.size()):
		var amount: float = float(supply_remainders.get(index,0.0)) + (reserve_capacity(index) / 5.0 if weapon(index).get("heat") is Dictionary else capacity(index)) * rounds * 2.0
		var whole := floori(amount + 0.000001)
		reserves[index] = mini(reserve_capacity(index), int(reserves[index]) + whole)
		supply_remainders[index] = 0.0 if reserves[index] == reserve_capacity(index) else amount - whole

func activate_slot(index: int) -> void:
	if not simulated_slots.has(index): simulated_slots.append(index)

func step_timers_script(delta: float) -> void:
	for index in simulated_slots:
		if weapon_ready[index] != 0: weapon_ready[index] = maxf(0, weapon_ready[index] - delta)
		if reloads[index] > 0:
			reloads[index] = maxf(0, reloads[index] - delta)
			if reloads[index] == 0:
				var transferred := mini(capacity(index) - int(actor.ammo[index]), int(reserves[index]))
				actor.ammo[index] += transferred; reserves[index] -= transferred; empty_notified[index] = false
				actor.feedback.emit(actor, "reloadEnd", {"slot":index})
		var heat = heat_specs[index]
		if heat is Dictionary and (heats[index] != 0 or locked[index]):
			heats[index] = maxf(0, heats[index] - float(heat.get("overheatRecovery" if locked[index] else "recovery", 7.5)) * delta)
			if heats[index] == 0: locked[index] = false
