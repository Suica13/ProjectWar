extends Node
const MAX_CONVERGENCE := deg_to_rad(10.0)
const Launcher = preload("res://scripts/core/launcher_rules.gd")
var actor: WarCombatActor
# One entry per rotating mount, even on multi-barrel turrets. Each trigger
# reserves one station for its complete sequence, including post-burst reload.
class Battery:
	var stations: Array = []
	var ready_at := PackedFloat64Array()
	var cursor := 0
	var cycle: float

	func _init(w: Dictionary) -> void:
		var mounts: Array = w.muzzle.mounts
		var groups := {}
		for i in mounts.size():
			var bone: String = str(i) if w.turretTiming.get("fixedMounts", false) else mounts[i].bone
			if not groups.has(bone):
				groups[bone] = []
				stations.append(groups[bone])
			groups[bone].append(i)
		ready_at.resize(stations.size())
		cycle = float(w.turretTiming.offsets.back()) + float(w.turretTiming.cooldown)

	func reserve(now: float) -> int:
		for i in stations.size():
			var station := (i + cursor) % stations.size()
			if ready_at[station] > now + 0.000001: continue
			ready_at[station] = now + cycle
			cursor = (station + 1) % stations.size()
			return station
		return -1

	func barrel(station: int, round_index: int) -> int:
		var barrels: Array = stations[station]
		return barrels[round_index % barrels.size()]

var battery_clock := 0.0
# Immutable for the lifetime of a loadout. Dynamic ammo, timers and heat
# stay in the original arrays used by prediction, supply and the HUD.
class SlotPlan:
	var battery: Battery
	var charge: float
	var charge_stage: Dictionary
	var charged_release: Dictionary
	var primary_repeat: bool
	var secondary_repeat: bool
	var wrist: bool
	var has_heat: bool
	# Heat controls the lockout. Only weapons without a separate magazine
	# may spend a reserve round directly at the muzzle.
	var reserve_feed: bool
	var recovery: float
	var hot_recovery: float
	var reload_time: float
	var ranged: bool
	var damage_rate: float
	var max_range: float
	var sniper: bool
	var reserve_limit: int
	var cooldown: float
	var offsets := PackedFloat64Array()
	var fixed_barrels := PackedInt32Array()
	var artillery_start := 0.0

	func _init(w: Dictionary, reserve: int) -> void:
		reserve_limit = reserve
		charge = float(w.get("chargeSeconds", 0))
		primary_repeat = w.get("combos", []).is_empty() and Launcher.repeats(w)
		secondary_repeat = Launcher.repeats(w, true)
		if preload("res://scripts/core/weapon_modules.gd").kind(w)=="bits":
			primary_repeat = true
			secondary_repeat = true
		wrist = w.get("symmetricWrist",false)
		has_heat = w.get("heat") is Dictionary
		reserve_feed = has_heat and w.get("energyMode") != "hybrid"
		if has_heat:
			recovery = float(w.heat.get("recovery", 7.5))
			hot_recovery = float(w.heat.get("overheatRecovery", 7.5))
		var tuning: Dictionary = w.get("tuning", {})
		# Target selection reads this data several times per decision. Only
		# equipment changes can alter the underlying tuning.
		ranged = w.get("combos", []).is_empty()
		var damage := maxf(float(w.get("damage", 0)), float(w.get("explosionDamage", 0)))
		damage_rate = damage / maxf(0.2, float(tuning.get("interval", 1)))
		if w.has("irradiation") and not w.irradiation.get("short",false): damage_rate *= int(w.irradiation.ticks)
		max_range = float(w.get("mortar", tuning).get("range", 150))
		sniper = w.get("category", "") == "sniper" or str(w.get("template", "")).begins_with("sniper_")
		reload_time = 1.0 if w.get("parameters", {}).get("kind", "") == "head_vulcan" else maxf(0.1, float(tuning.get("reload", 2)))
		if w.has("turretTiming") and not w.turretTiming.get("offsets", []).is_empty() and not w.get("muzzle", {}).get("mounts", []).is_empty():
			battery = Battery.new(w)
			offsets = PackedFloat64Array(w.turretTiming.offsets)
			cooldown = battery.cycle / battery.stations.size()
			damage_rate = damage * offsets.size() / cooldown
			return
		if w.get("irradiation",{}).get("short",false):
			# All emitters belong to one action, even when the source gun has
			# a burst schedule. Don't spend more ammunition during the warning.
			cooldown = maxf(float(tuning.get("interval",0.0)),float(tuning.get("windup",0.0))+w.irradiation.warningSeconds+w.irradiation.duration)
			offsets.append(float(tuning.get("windup",0.0)))
			return
		var burst: Dictionary = w.get("mortar", w.get("volley", w.get("burst", {})))
		var count := maxi(1, int(burst.get("count", 1)))
		var interval := float(burst.get("interval", 0.1))
		var windup := float(tuning.get("windup", 0))
		var schedule: Array = burst.get("schedule", [])
		var recovery := float(w.get("burstRecovery", 0.05 if count > 1 else 0.0))
		cooldown = maxf(0.01, maxf(float(tuning.get("interval", 0.5)), windup + (count - 1) * interval + recovery))
		# Imported mortar clips and shell schedules share the source timeline.
		# Start at the first discharge, even when a new port also sets tuning.windup.
		if w.has("mortar"):
			if w.get("locksActions", true): cooldown = maxf(cooldown, float(burst.get("channel", 3)))
			windup = 0.0
			if not schedule.is_empty(): artillery_start = maxf(0.0, float(schedule[0].get("time", 0)))
		offsets.resize(count)
		var mount_count: int = w.get("muzzle", {}).get("mounts", []).size()
		if burst.get("fixedBarrels", false) and mount_count > 0:
			fixed_barrels.resize(count)
		for number in count:
			var offset := number * interval
			if number < schedule.size(): offset = float(schedule[number].get("time", artillery_start + offset)) - artillery_start
			offsets[number] = windup + offset
			if not fixed_barrels.is_empty():
				var barrel := int(schedule[number].get("barrel",number)) if number < schedule.size() else number
				fixed_barrels[number] = posmod(barrel,mount_count)

var plans: Array[SlotPlan] = []
var reload_candidates := PackedInt32Array()
var _free_jobs: Array[Dictionary] = []

var reserves: Array = []
var capacities := PackedInt32Array()
const TOOL_ID := "Common_MultiTool"
var resource_slot := -1
var simulated_slots := PackedInt32Array()
var sensor_reach := 0.0
var lock_seconds := PackedFloat32Array()
var lock_candidates: Array[WarCombatActor] = []
var active_weapons: Array[Dictionary] = []
const AMMO_SUPPLY_INTERVAL := 2.0
var supply_elapsed := 0.0
var supply_remainders: Dictionary = {}
var empty_notified: Array = []
var lock_targets: Array = []
var lock_progress: Array = []
var switch_remaining := 0.0
# Value sentinels, never aliases of the state replaced by network corrections.
var zero_timers: Array = []
var cold_slots: Array = []
var full_magazines: Array = []
var weapon_ready: Array = []
var reloads: Array = []
var heats: Array = []
var locked: Array = []
var barrels: Array = []
var jobs: Array = []
var primary_held := false
var wrist_active := false
var stream_heading := INF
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
var aiming_artillery := -1
var artillery_slot := -1
var artillery_age := 0.0
var channel_remaining := 0.0
var channel_target := Vector2.ZERO

# Prepare local timing once per loadout. Never retime the shared catalog,
# clash finisher, or an already adjusted stage on respawn.
const MELEE_COOLDOWN := 1.0
const MELEE_RECOVERY_SCALE := 0.75
const B_WINDUP_LIMIT := 0.14

static func timed_melee_weapon(source: Dictionary, animations: Dictionary = {}) -> Dictionary:
	var first: Dictionary = source.combos[0]
	var tail := maxf(0.0, float(first.get("animationDuration", 1.2)) - float(first.get("hitEnd", 0.44))) * MELEE_RECOVERY_SCALE
	# A configured return is already in gameplay seconds, after the hit window.
	var tuning: Dictionary = source.get("tuning", {})
	tail = maxf(0.0, float(tuning.get("returnTime", tail)))
	var weapon_copy := source.duplicate()
	weapon_copy.recovery = MELEE_COOLDOWN
	weapon_copy.combos = source.combos.duplicate()
	for i in source.combos.size():
		var stage: Dictionary = source.combos[i].duplicate()
		var start := float(stage.get("hitStart", 0.24))
		var end := float(stage.get("hitEnd", 0.44))
		if source.has("meleeCharge"):
			stage.chargeReleaseTime = clampf(source.meleeCharge.get("raiseSeconds",start*0.85),0.0,start)
		var original_tail := maxf(0.0, float(stage.get("animationDuration", 1.2)) - end)
		var clip := str(stage.get("clip", source.get("clip", ""))).get_slice("__Armory_", 0)
		if clip in ["Common_Melee_B", "Common_Melee_B_L", "Common_Melee_Double_B"]:
			var advance := maxf(0.0, start - B_WINDUP_LIMIT)
			stage.sourceWindup = stage.get("sourceWindup", start)
			stage.hitStart = start - advance
			end -= advance
			stage.hitEnd = end
		# Some imported swings borrow another weapon's timing but use the
		# chassis's own clip. Fit the actual remaining frames to the return.
		if tuning.has("returnTime"):
			var animation: Dictionary = animations.get(stage.get("clip", clip), {})
			var rate := float(stage.get("playbackRate", 1.0))
			var hit_start := float(stage.get("hitStart", start))
			var windup := float(stage.get("sourceWindup", hit_start))
			if rate > 0.0 and float(animation.get("duration", 0.0)) > windup:
				# A charged spin leaves the raised pose before the damage window opens.
				var swing_start := float(stage.get("chargeReleaseTime",hit_start))
				original_tail = maxf(0.0, (float(animation.duration) - windup) / rate - (end - swing_start))
		stage.animationDuration = end + tail
		stage.returnRate = original_tail / tail if tail > 0.0 else 1.0
		weapon_copy.combos[i] = stage
	return weapon_copy

func reset() -> void:
	stream_heading = INF
	battery_clock = 0.0
	resource_slot = actor.weapon_ids.find(TOOL_ID)
	wrist_active = false
	var count: int = actor.model.weapons.size()
	weapon_ready = []; reloads = []; heats = []; locked = []; barrels = []; actor.ammo = []; reserves = []; empty_notified = []; supply_elapsed = 0.0; supply_remainders.clear()
	capacities.resize(count); lock_seconds.resize(count)
	active_weapons.assign(actor.model.weapons)
	plans.resize(count)
	_free_jobs.clear()
	simulated_slots.clear()
	for slot in actor.model.main_slots + actor.model.secondary_slots:
		activate_slot(int(slot))
	for index in range(count):
		var w := active_weapons[index]
		if not w.get("combos", []).is_empty():
			w = timed_melee_weapon(w, actor.model.animations)
			active_weapons[index] = w
		if beam_reserve_limit(w) > 0 and not w.get("heat") is Dictionary:
			var spec: Dictionary = w.get("parameters", {})
			w.heat = {"perShot":float(spec.get("heat",30)),"recovery":float(spec.get("recovery",7.5)),"overheatRecovery":float(spec.get("overheatedRecovery",10))}
		capacities[index] = magazine_capacity(w)
		lock_seconds[index] = float(w.get("lockSeconds", 0))
		var plan := SlotPlan.new(w, initial_reserve(w))
		if not plan.ranged:
			plan.cooldown = MELEE_COOLDOWN
			if plan.charge > 0 and w.has("meleeCharge"):
				# Both releases use the same standalone spin, timed once above.
				plan.charge_stage = w.combos[0].duplicate()
				var strike := plan.charge_stage
				var base: Dictionary = strike.get("damageComponents",w.damageComponents).duplicate()
				for key in base: base[key] *= float(w.meleeCharge.get("baseDamageMultiplier",1.0))
				strike.damageComponents = base
				var dp := float(strike.get("dpDamage",w.get("nativePayload",{}).get("DpDamage",0)))
				strike.dpDamage = dp * float(w.meleeCharge.get("baseDpMultiplier",1.0))
				strike.sweepScale = maxf(0.1,w.meleeCharge.get("sweepScale",1.0))
				strike.boostLungeSpeedPercent = w.get("boostLungeSpeedPercent",75)
				plan.charged_release = _charged_release(w,strike)
				plan.charged_release.dpDamage = dp * float(w.meleeCharge.get("fullDpMultiplier",w.meleeCharge.get("baseDpMultiplier",1.0)))
		plans[index] = plan
		weapon_ready.append(0.0); reloads.append(0.0); heats.append(0.0); locked.append(false); barrels.append(0)
		actor.ammo.append(0 if plan.reserve_feed else capacities[index]); reserves.append(plan.reserve_limit); empty_notified.append(false)
		w["locksActions"] = bool(w.get("locksActions", w.has("mortar")))
	zero_timers = weapon_ready.duplicate()
	cold_slots = locked.duplicate()
	full_magazines = actor.ammo.duplicate()
	# Only an equipped sniper or mortar extends AI sight. Rebuild with the
	# loadout, including form changes, rather than scanning it per target.
	sensor_reach = 0.0
	for index in simulated_slots:
		var plan := plans[index]
		if plan.sniper or active_weapons[index].has("mortar"):
			sensor_reach = maxf(sensor_reach, plan.max_range)
	switch_remaining = 0; channel_remaining = 0; aiming_artillery = -1; artillery_slot = -1; artillery_age = 0
	lock_targets.resize(count); lock_targets.fill(null); lock_progress.resize(count); lock_progress.fill(0.0)
	secondary_charge = 0; secondary_charge_slot = -1
	jobs.clear(); special_stage = {}; counter_stance = false; combo = -1; charge = 0; charge_slot = -1; primary_held = false; secondary_held = false
	combo_slot = -1; combo_age = 0; combo_buffered = false; melee_payload = {}; channel_target = Vector2.ZERO

const Modes = preload("res://scripts/core/cannon_modes.gd")

func cycle_mode(index:int) -> bool:
	if index<0 or index>=active_weapons.size() or index!=actor.slot and index!=actor.secondary_slot: return false
	var w := active_weapons[index]
	if not Modes.supports(w): return false
	active_weapons[index] = Modes.switch(w,actor.model.weapons[index])
	actor.feedback.emit(actor, "switchRanged", {})
	return true

func weapon(index: int) -> Dictionary:
	return active_weapons[clampi(index, 0, active_weapons.size()-1)] if not active_weapons.is_empty() else actor.model.weapons[clampi(index, 0, actor.model.weapons.size()-1)]
func capacity(index: int) -> int:
	return capacities[clampi(index, 0, capacities.size() - 1)] if not capacities.is_empty() else magazine_capacity(weapon(index))
static func magazine_capacity(w: Dictionary) -> int:
	# The turret's own round sequence and reload timer replace the shared
	# ten-round fallback, which used to cut overlapping AA bursts short.
	if w.has("turretTiming") and w.get("infiniteAmmo", false): return 0
	if w.get("id") == TOOL_ID: return maxi(10, int(w.get("ammoCapacity",1000)))
	if w.get("type", "") in ["melee", "welder"] or w.get("id", "") == "none": return 0
	if w.has("ammoCapacity"):return maxi(1,int(w.ammoCapacity))
	if w.get("category", "") == "sniper" or str(w.get("template", "")).begins_with("sniper_"):
		return 15 if w.get("type", "") == "beam" else 5
	var beam_magazines := {"beam_gun_single":40,"beam_spray":40,"beam_spray_gun":40,"beam_shotgun":15,"beam_rifle_single":25,"beam_rifle_charge":25}
	if beam_magazines.has(w.get("template", "")): return beam_magazines[w.template]
	return maxi(1, int(w.get("ammoCapacity", w.get("tuning", {}).get("magazine", 0))) if int(w.get("tuning", {}).get("magazine", 0)) > 0 or w.has("ammoCapacity") else maxi(10, int(w.get("mortar", w.get("volley", w.get("burst", {}))).get("count", 1))))
func melee_active() -> bool:
	return combo >= 0
func clash_finishing() -> bool:
	return melee_active() and not special_stage.is_empty() and melee_payload.get("clash_finisher", false)
func attacking() -> bool:
	return melee_active() or not jobs.is_empty() or charge_slot >= 0 or secondary_charge_slot >= 0
func channeling() -> bool:
	if channel_remaining > 0: return true
	if jobs.is_empty(): return false
	for job in jobs:
		if job.payload.get("locksActions", false): return true
	return false
func action_locked() -> bool:
	# Wind-up occupies the weapon without entering the artillery motor's
	# channel_target steering mode. The player can still aim and move.
	for job in jobs:
		if job.payload.get("id") == "EF_SHM": return true
	return aiming_artillery >= 0 or channeling() or not special_stage.is_empty() or not actor.clash.is_empty()
func shield_blocked(index: int) -> bool:
	return actor.shield_hp <= 0 and weapon(index).get("requiresIntactShield", false)

# Physical damage prevents use, not selection. All firing paths use this check,
# including shots queued before an arm or a shield was lost.
func damage_blocked(index: int) -> bool:
	if not actor.sfs_unit.is_empty() and weapon(index).has("mortar"): return true
	if shield_blocked(index): return true
	if actor.broken_parts.is_empty(): return false
	var w := weapon(index)
	for part in w.get("requiredParts", []):
		if actor.broken_parts.has(part): return true
	var alternatives: Array = w.get("anyParts", [])
	for part in alternatives:
		if not actor.broken_parts.has(part): return false
	return not alternatives.is_empty()

func interrupt_wrist() -> void:
	actor.visual.stop_wrist_fire()
	if not wrist_active: return
	for i in range(jobs.size()-1,-1,-1):
		if jobs[i].payload.get("symmetricWrist",false): jobs.remove_at(i)
	wrist_active = false

func cancel_broken_weapons() -> void:
	if (wrist_active or actor.visual.wrist_until >= 0) and actor.broken_parts.has("leftArm" if actor.visual.wrist_barrel==0 else "rightArm"):
		interrupt_wrist()
	if artillery_slot >= 0 and damage_blocked(artillery_slot): interrupt_artillery()
	for i in range(jobs.size() - 1, -1, -1):
		if jobs[i].has("slot") and damage_blocked(jobs[i].slot): jobs.remove_at(i)
	if charge_slot >= 0 and damage_blocked(charge_slot):
		charge_slot = -1
		charge = 0.0
	if secondary_charge_slot >= 0 and damage_blocked(secondary_charge_slot):
		secondary_charge_slot = -1
		secondary_charge = 0.0
	if melee_active() and damage_blocked(combo_slot):
		combo = -1
		special_stage = {}
		combo_buffered = false
		actor.visual.attack_rate = 1.0
	if damage_blocked(actor.slot):
		counter_stance = false
		actor.visual.attack_clip = ""
		channel_remaining = 0.0
	for index in simulated_slots:
		if damage_blocked(index):
			lock_progress[index] = 0.0
			lock_targets[index] = null
			reloads[index] = 0.0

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
	if damage_blocked(index) or plans[index].reserve_feed or capacities[index] <= 0: return
	if index == charge_slot or index == secondary_charge_slot: return
	if actor.ammo[index] >= capacities[index] or reloads[index] > 0: return
	if reserves[index] <= 0: return
	reloads[index] = plans[index].reload_time
	actor.feedback.emit(actor, "reloadStart", {"slot":index})

func interrupt_artillery() -> void:
	aiming_artillery = -1
	if artillery_slot < 0: return
	artillery_slot = -1; artillery_age = 0; channel_remaining = 0; jobs.clear()
	actor.visual.attack_clip = ""; actor.visual.pose_valid = false

# A symmetric wrist weapon owns the firing input through the last round.
# Dedicated alternating launchers keep their existing barrel schedule.
func wrist_busy() -> bool:
	for job in jobs:
		if job.payload.get("symmetricWrist",false): return true
	return false

func step(delta: float) -> void:
	battery_clock += delta
	wrist_active = wrist_active and wrist_busy()
	if not actor.clash.is_empty():
		primary_held = actor.order_fire; secondary_held = actor.order_secondary
		return
	switch_remaining = maxf(0, switch_remaining - delta)
	if artillery_slot >= 0:
		artillery_age += delta
		if artillery_age >= float(weapon(artillery_slot).mortar.channel) or actor.hp <= 0 or actor.stun_remaining > 0:
			artillery_slot = -1; actor.visual.attack_clip = ""; actor.visual.pose_valid = false
	channel_remaining = maxf(0, channel_remaining - delta)
	var main := actor.slot
	var offhand := actor.secondary_slot
	if lock_seconds[main] > 0: _update_lock(main, delta)
	if offhand >= 0 and lock_seconds[offhand] > 0: _update_lock(offhand, delta)
	var main_before: float = weapon_ready[main] if actor.order_fire and primary_held else 0.0
	var sub_before: float = weapon_ready[offhand] if offhand >= 0 and actor.order_secondary and secondary_held else 0.0
	step_timers_script(delta)
	if actor.cargo != null: return
	if not actor.order_fire and not actor.order_secondary and not primary_held and not secondary_held and actor.stun_remaining <= 0 and aiming_artillery < 0 and reload_candidates.is_empty() and not attacking():
		actor.publish_weapon_state()
		return
	if aiming_artillery >= 0:
		_turn_artillery(delta)
		return
	if actor.stun_remaining > 0:
		jobs.clear(); channel_remaining = 0; combo = -1; charge_slot = -1; charge = 0; secondary_charge = 0; secondary_charge_slot = -1; counter_stance = false
		if not special_stage.is_empty(): special_stage = {}
	else:
		if melee_active(): _step_melee(delta)
		if not jobs.is_empty():
			for index in range(jobs.size() - 1, -1, -1):
				var job: Dictionary = jobs[index]
				job.remaining -= delta
				if job.remaining <= 0:
					_emit(job.slot, job.payload, job.get("station", -1), job.get("round_index", 0))
					jobs.remove_at(index)
					job.clear()
					_free_jobs.append(job)
		for i in reload_candidates:
			if actor.ammo[i] <= 0 and reloads[i] <= 0 and reserves[i] > 0: reload_weapon(i)
		var wrist:bool = (actor.order_secondary or secondary_held or secondary_charge_slot >= 0) and actor.secondary_slot >= 0 and plans[actor.secondary_slot].wrist
		if wrist and actor.order_secondary and (not secondary_held or weapon(actor.secondary_slot).get("fireMode")=="auto"):
			trigger(actor.secondary_slot)
		if not wrist_active and (actor.order_fire or primary_held or charge_slot >= 0):
			var plan := plans[actor.slot]
			if plan.charge > 0:
				_step_charge(actor.slot,delta,false)
			elif actor.order_fire and (not primary_held or weapon_ready[actor.slot] <= 0 and plan.primary_repeat):
				if melee_active():
					if not primary_held and combo_slot == actor.slot: combo_buffered = true
				else: _fire_held(actor.slot, main_before, delta)
		if not wrist and actor.secondary_slot >= 0 and (actor.order_secondary or secondary_held or secondary_charge_slot >= 0):
			var secondary := plans[actor.secondary_slot]
			if secondary.charge > 0:
				_step_charge(actor.secondary_slot,delta,true)
			elif actor.order_secondary and (not secondary_held or weapon_ready[actor.secondary_slot] <= 0 and secondary.secondary_repeat):
				_fire_held(actor.secondary_slot, sub_before, delta)
	primary_held = actor.order_fire and not wrist_active
	secondary_held = actor.order_secondary
	actor.publish_weapon_state()

func _step_charge(index: int, delta: float, offhand: bool) -> void:
	var plan := plans[index]
	var down: bool = actor.order_secondary if offhand else actor.order_fire
	var slot := secondary_charge_slot if offhand else charge_slot
	var elapsed := secondary_charge if offhand else charge
	if not plan.ranged and melee_active(): return
	if not plan.ranged and (actor.guarding or actor.hp <= 0 or action_locked() or damage_blocked(index)):
		slot = -1
		elapsed = 0.0
	elif down:
		if melee_active() or damage_blocked(index) or weapon_ready[index] > 0 or actor.guarding or locked[index] or reloads[index] > 0: return
		if plan.ranged and actor.ammo[index] <= 0 and not (plan.reserve_feed and reserves[index] > 0): return
		if slot != index:
			actor.feedback.emit(actor,"chargeStart",{"slot":index})
			slot = index
			elapsed = 0.0
		var was_full := elapsed >= plan.charge
		elapsed += delta
		if not was_full and elapsed >= plan.charge-0.000001:
			elapsed = maxf(elapsed,plan.charge)
			actor.feedback.emit(actor,"chargeReady",{"slot":index})
	elif slot >= 0:
		if slot == index and (elapsed >= plan.charge or not weapon(slot).has("irradiation")):
			trigger(slot,elapsed >= plan.charge)
		slot = -1
		elapsed = 0.0
	if offhand:
		secondary_charge_slot = slot
		secondary_charge = elapsed
	else:
		charge_slot = slot
		charge = elapsed

# Preserve the fractional part of a held automatic weapon's cooldown across ticks.
# Never accumulate shots while idle, switching weapons, or waiting for a reload.
func _fire_held(index: int, previous: float, delta: float) -> void:
	var plan := plans[index]
	var carry := 0.0
	if previous > 0.0 and previous <= plan.cooldown and plan.ranged and plan.offsets.size() == 1 and plan.offsets[0] == 0.0 and switch_remaining <= 0.0:
		carry = clampf(delta - previous, 0.0, 0.1)
	while trigger(index):
		if carry <= 0.0 or weapon_ready[index] <= 0.0: return
		var remaining: float = weapon_ready[index] - carry
		weapon_ready[index] = maxf(0.0, remaining)
		if remaining > 0.0: return
		carry = -remaining

func trigger(index: int, charged: bool = false) -> bool:
	activate_slot(index)
	if action_locked() or melee_active(): return false
	var w := weapon(index)
	if plans[index].wrist:
		if charge_slot >= 0 or not jobs.is_empty(): return false
	elif index == actor.slot and wrist_active: return false
	if actor.hp <= 0 or actor.stun_remaining > 0 or actor.guarding or channel_remaining > 0 or weapon_ready[index] > 0 or reloads[index] > 0 or locked[index]: return false
	const Modules = preload("res://scripts/core/weapon_modules.gd")
	if damage_blocked(index) or Modules.blocked(w,actor) or w.get("placeholder", false) or w.id == "none": return false
	if Modules.kind(w) == "bits":
		if not Modules.valid_lock(actor,guided_target(index),w): return false
		if actor.get_parent().projectile_system.modules.busy(actor,w.id): return false
	if Modules.kind(w) == "sonar" and not (actor.over_water or actor.submerged): return false
	if index != resource_slot and capacity(index) > 0 and actor.ammo[index] <= 0 and not (plans[index].reserve_feed and reserves[index] > 0):
		reload_weapon(index)
		if not empty_notified[index]: actor.feedback.emit(actor, "empty", {}); empty_notified[index] = true
		return false
	if index == actor.slot and actor.visual.wrist_until >= 0: actor.visual.stop_wrist_fire()
	if w.has("mortar"):
		var target: Vector2 = actor.order_target
		if not _legal_artillery_target(w.mortar, target): return false
		var heading := actor.position.angle_to_point(target)
		if absf(angle_difference(actor.facing, heading)) > 0.001:
			aiming_artillery = index
			channel_target = target
			actor.order_move = Vector2.ZERO
			actor.order_aim = Vector2.from_angle(actor.facing)
			actor.order_boost = false
			actor.order_fire = false
			actor.order_secondary = false
			return true
	if w.get("counter", {}).get("enabled", false) and w.get("counter", {}).get("active", false):
		counter_stance = true; actor.visual.state_clip = "Common_Guard_A_L"; return true
	if not w.get("combos", []).is_empty():
		# Out-of-chain indices identify full and partial releases on replicas.
		if plans[index].charge > 0 and not plans[index].charge_stage.is_empty():
			var held := charge if index == charge_slot else secondary_charge if index == secondary_charge_slot else 0.0
			var raised := float(plans[index].charge_stage.chargeReleaseTime)
			_begin_melee(index,w.combos.size() + int(not charged),raised if charged else minf(held,raised))
		else:
			_begin_melee(index,0)
		return true
	# Per-shot keys live on the payload. Only copy nested specs that we edit.
	# Charged weapons already clone their full payload in charged_weapon().
	var shot := w.duplicate()
	if plans[index].wrist:
		wrist_active = true
		shot.wrist_barrel = int(actor.broken_parts.has("leftArm"))
		actor.visual.show_wrist_fire(shot.wrist_barrel)
		actor.visual.wrist_until = actor.visual.clock + float(shot.tuning.get("windup",0)) + 0.15
	shot["guidance_target"] = guided_target(index)
	var plan := plans[index]
	var station := -1
	if plan.battery != null:
		station = plan.battery.reserve(battery_clock)
		if station < 0: return false
	var is_mortar := w.has("mortar")
	if is_mortar:
		artillery_slot = index; artillery_age = plan.artillery_start
		actor.facing = actor.position.direction_to(actor.order_target).angle()
		# The first salvo queries sprite transforms before the next motor tick.
		actor.visual.rotation = actor.facing
		actor.order_aim = Vector2.from_angle(actor.facing)
		channel_remaining = maxf(0.0, float(w.mortar.get("channel", 3)) - artillery_age) if w.get("locksActions", false) else 0.0; channel_target = actor.order_target
		shot["runtime_ground_target"] = channel_target
	var stop_duration := float(w.get("stopToFireDuration", 0))
	if not is_mortar and stop_duration > 0.0:
		# Both motors face channel_target while braced. Direct cannon fire uses
		# the current barrel heading, not the previous artillery target.
		actor.order_aim = Vector2.from_angle(actor.facing)
		channel_target = actor.position + actor.order_aim * maxf(1.0, float(w.tuning.get("range", 1500)))
	channel_remaining = maxf(channel_remaining, stop_duration)
	if charged:
		shot = preload("res://scripts/core/developer_weapon_rules.gd").charged_weapon(shot)
	if actor.order_scoped and shot.get("projectile", {}).has("scopedSpreadAngle"):
		if not charged: shot.projectile = shot.projectile.duplicate()
		shot.projectile.spreadAngle = float(shot.projectile.scopedSpreadAngle)
	weapon_ready[index] = maxf(plan.cooldown, channel_remaining)
	var clip = shot.get("clip")
	if not plans[index].wrist and clip is String and not clip.is_empty(): actor.visual.play_attack(clip)
	for number in plan.offsets.size():
		var delay := plan.offsets[number]
		if (station >= 0 or is_mortar or w.get("type") == "welder") and delay <= 0.0:
			_emit(index, shot, station, number)
			continue
		var job: Dictionary = {} if _free_jobs.is_empty() else _free_jobs.pop_back()
		job.remaining = delay
		job.slot = index
		job.payload = shot
		if station >= 0:
			job.station = station
		if station >= 0 or not plan.fixed_barrels.is_empty():
			job.round_index = number
		# Keep the last frame of a held charge lit until the queued shot emits.
		if plan.charge > 0 and delay == plan.offsets[0]:
			job.charge_elapsed = charge if index == charge_slot else secondary_charge
		jobs.append(job)
	return true

# Range comes from the reticle, but yaw still follows the motor. Correct only
# the lateral muzzle offset, before projectile spread and owner replication.
static func converged_bearing(center: Vector2, muzzle: Vector2, target: Vector2, bearing: float) -> float:
	var forward := Vector2.from_angle(bearing)
	var aim := target - center
	if not aim.is_finite() or forward.dot(aim) <= 0.0: return bearing
	var ray := forward * aim.length() - (muzzle - center)
	if forward.dot(ray) <= 0.0: return bearing
	return bearing + clampf(forward.angle_to(ray), -MAX_CONVERGENCE, MAX_CONVERGENCE)

# A throw can be steered with the wrist at release. Only lead a unit under
# the reticle, once, without changing facing or homing through a corner.
func _throw_bearing(origin: Vector2, bearing: float, weapon: Dictionary) -> float:
	var aim := actor.order_target
	var forward := Vector2.from_angle(bearing)
	if not aim.is_finite() or forward.dot(aim - actor.position) <= 0.0: return bearing
	var world = actor.get_parent()
	if world is WarBattleWorld and origin.distance_squared_to(aim) <= pow(float(weapon.tuning.range) + 60.0, 2):
		var nearest := INF
		var target: WarCombatActor
		for other in world.spatial.nearby(aim, 64.0):
			if other.team == actor.team or other.hp <= 0 or other.awaiting_deployment or other.exploded: continue
			var d := aim.distance_squared_to(other.position)
			if d < nearest and d <= minf(other.hit_radius_squared, 48.0 * 48.0):
				target = other
				nearest = d
		if target != null and not target.velocity.is_zero_approx() and world.line_clear(origin, target.position):
			var time := origin.distance_to(target.position) / maxf(1.0, float(weapon.tuning.speed))
			aim = target.position + (target.velocity * time).limit_length(60.0)
	var ray := aim - origin
	if forward.dot(ray) <= 0.0: return bearing
	const WRIST_LIMIT := deg_to_rad(40.0)
	return bearing + clampf(forward.angle_to(ray), -WRIST_LIMIT, WRIST_LIMIT)

# The actual emitting barrel determines the origin and the independent turret yaw.
func launch_bearing(origin: Vector2, weapon: Dictionary, barrel: int) -> float:
	var muzzle: Dictionary = weapon.get("muzzle", {})
	if not muzzle.get("mounts", []).is_empty():
		muzzle = muzzle.mounts[barrel % muzzle.mounts.size()]
	var bearing := actor.body_facing() + float(actor.turret_angles.get(muzzle.get("bone", ""), 0))
	if weapon.get("type") == "welder" or Launcher.independent_landing(weapon): return bearing
	if weapon.get("template") == "tether_melee": return _throw_bearing(origin, bearing, weapon)
	return converged_bearing(actor.position, origin, weapon.get("runtime_ground_target", actor.order_target), bearing)

func barrel_blocked(w: Dictionary, barrel: int) -> bool:
	var mounts: Array = w.muzzle.mounts
	if barrel < 0 or barrel >= mounts.size(): return true
	if actor.broken_parts.is_empty(): return false
	var layer: String = actor.visual.muzzle_layer(w, mounts[barrel])
	return actor.broken_parts.has(actor.parts.layers.get(layer, ""))

func _emit(index: int, payload: Dictionary, station: int = -1, round_index: int = 0) -> void:
	if actor.hp <= 0 or actor.guarding or locked[index] or damage_blocked(index): return
	# A paired launcher owns specific rounds in the salvo. Check at discharge
	# so losing a hand during windup cancels only that hand, before charging ammo.
	var plan := plans[index]
	if not plan.fixed_barrels.is_empty():
		var fixed := plan.fixed_barrels[round_index]
		if barrel_blocked(payload, fixed): return
		payload = payload.duplicate()
		payload.fixed_barrel = fixed
		barrels[index] = fixed
	if payload.get("symmetricWrist",false):
		if actor.broken_parts.has("leftArm" if payload.wrist_barrel==0 else "rightArm"): return
		actor.visual.show_wrist_fire(payload.wrist_barrel)
	actor.invulnerable = 0
	if capacity(index) > 0:
		if actor.ammo[index] > 0: actor.ammo[index] -= 1
		elif plan.reserve_feed and reserves[index] > 0: reserves[index] -= 1
		else: return
	var heat = payload.get("heat")
	if heat is Dictionary:
		heats[index] += float(heat.get("perShot", 30))
		if heats[index] >= 100: heats[index] = 100; locked[index] = true
	if payload.get("individualTubes", false):
		# A partially used launcher can be reloaded between volleys.
		barrels[index] = capacity(index) - actor.ammo[index] - 1
	elif payload.get("symmetricWrist",false):
		# Choose once per burst. A broken arm cancels the queued rounds.
		barrels[index] = payload.wrist_barrel
	elif plan.fixed_barrels.is_empty() and not actor.broken_parts.is_empty() and not payload.get("anyParts", []).is_empty():
		var mounts: Array = payload.get("muzzle", {}).get("mounts", [])
		for attempt in mounts.size():
			var mount: Dictionary = mounts[barrels[index] % mounts.size()]
			var part := actor.parts.mount_part(mount, payload.anyParts)
			if not actor.broken_parts.has(part): break
			barrels[index] += 1
	# A linked pair consumes heat and ammunition once, but every muzzle
	# has its own projectile, trajectory, impact and owner event.
	var count := 1
	if payload.get("simultaneousMounts",false) and not payload.get("symmetricWrist",false) and not payload.has("irradiation"):
		count = maxi(1,payload.get("muzzle",{}).get("mounts",[]).size())
	payload["runtime_slot"] = index
	for i in count:
		var barrel: int = barrels[index]
		if station >= 0: barrel = plans[index].battery.barrel(station, round_index)
		var origin: Vector2 = actor.visual.muzzle_position(index, barrel, round_index if station >= 0 else barrel)
		var angle := launch_bearing(origin, payload, barrel)
		barrels[index] += 1
		if payload.has("delivery") and payload.delivery.get("kind")=="wire":
			payload = payload.duplicate()
			payload.wire_barrel = barrel
		actor.fired.emit(actor, origin, Vector2.from_angle(angle), payload)
	if capacity(index) > 0 and actor.ammo[index] == 0 and not plan.reserve_feed:
		reload_weapon(index)
		# A locking salvo can become reloadable only after its last job is removed.
		if reloads[index] <= 0 and reserves[index] > 0: reload_candidates.append(index)

static func _charged_release(w: Dictionary, release: Dictionary) -> Dictionary:
	var stage: Dictionary = release.duplicate()
	var tail := float(stage.animationDuration)-float(stage.hitEnd)
	var extra := maxf(0.0,w.meleeCharge.extraRecovery)
	# Stretch only the return frames, keeping the active hit window intact.
	stage.returnRate *= tail / maxf(0.001,tail+extra)
	stage.animationDuration += extra
	stage.chargedMelee = true
	stage.additionalMovementBaseDistance = float(stage.get("additionalMovementBaseDistance",0))*maxf(0,w.meleeCharge.get("lungeMultiplier",1.0))
	var components: Dictionary = stage.get("damageComponents",w.damageComponents).duplicate()
	for key in components: components[key] *= float(w.meleeCharge.damageMultiplier)
	stage.damageComponents = components
	return stage

func _begin_melee(index: int, number: int, prepared := 0.0) -> void:
	actor.invulnerable = 0
	var w := weapon(index)
	special_stage = {}
	combo = number; combo_slot = index; combo_age = prepared; combo_buffered = false; serial += 1
	var stage := current_stage()
	melee_payload = w.duplicate()
	melee_payload.damageComponents = preload("res://scripts/core/developer_weapon_rules.gd").stage_components(stage,w).duplicate(true)
	if stage.has("chargeReleaseTime"):
		melee_payload.damage = 0.0
		for value in melee_payload.damageComponents.values(): melee_payload.damage += value
		melee_payload.damagePerShot = melee_payload.damage
		melee_payload.damageProfile = w.damageProfile.duplicate(true)
		melee_payload.damageProfile.direct.components = melee_payload.damageComponents
		melee_payload.damageProfile.direct.dp = stage.dpDamage
	melee_payload["melee_stage"] = stage
	melee_payload["hit_ids"] = {}
	melee_payload["attack_id"] = serial
	var lunge: bool = (number == 0 or stage.has("chargeReleaseTime")) and actor.boosting and not w.get("actionWeapon", false)
	melee_payload["boost_lunge"] = lunge
	if lunge:
		actor.boost_heat = minf(actor.motor.boost_capacity, actor.boost_heat + actor.abilities.boost_action_cost(float(w.get("boostLungeHeat", 10))))
		if actor.boost_heat >= actor.motor.boost_capacity and actor.abilities.active.get("type", "") != "overboost":
			actor.boost_exhausted = true; actor.boosting = false; actor.motor.boost_cooldown = 0.1
	actor.visual.attack_rate = float(stage.get("playbackRate", 1))
	actor.visual.play_attack(stage.get("clip", w.get("clip", "Common_Melee_A")))
	actor.feedback.emit(actor, "meleeSwing", {"effects": stage.get("swingEffects", []), "weapon": w})

func _step_melee(delta: float) -> void:
	if not melee_active(): return
	if damage_blocked(combo_slot):
		cancel_broken_weapons()
		return
	actor.invulnerable = 0
	combo_age += delta
	var w := active_weapons[combo_slot]
	var stage := current_stage()
	if combo_age >= float(stage.get("hitStart", 0.24)) and combo_age <= float(stage.get("hitEnd", 0.44)):
		actor.fired.emit(actor, actor.position, Vector2.from_angle(actor.body_facing()), melee_payload)
	var duration := float(stage.get("animationDuration", 1.2))
	if special_stage.is_empty() and combo_buffered and not stage.has("chargeReleaseTime") and combo + 1 < w.combos.size() and combo_age >= float(stage.get("hitEnd", 0.4)) + 0.08:
		_begin_melee(combo_slot, combo + 1)
	elif combo_age >= duration:
		if special_stage.is_empty() and actor.visual.attack_clip == stage.get("clip", w.get("clip", "Common_Melee_A")):
			actor.visual.attack_clip = ""
			actor.visual.pose_valid = false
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

func _lunge_age(stage: Dictionary) -> float:
	# A held windup is already part of combo_age on release. Do not consume
	# the forward movement while the weapon is raised.
	return combo_age-float(stage.get("chargeReleaseTime",0.0))

func boost_lunge_multiplier() -> float:
	if not melee_active() or not special_stage.is_empty() or not melee_payload.get("boost_lunge", false): return 1.0
	var w := weapon(combo_slot)
	var stage := current_stage()
	var end := float(w.get("meleeMotion", {}).get("lungeDuration", minf(float(stage.get("additionalMovementEnd", 0.24)), float(stage.get("hitStart", 0.24)))))
	var age := _lunge_age(stage)
	return 1.0 + float(stage.get("boostLungeSpeedPercent",w.get("boostLungeSpeedPercent",50))) / 100.0 if age >= 0 and age < end else 1.0

func lunge_velocity() -> Vector2:
	if not melee_active(): return Vector2.ZERO
	var stage := current_stage()
	var start := float(stage.get("additionalMovementStart", 0))
	var end := float(stage.get("additionalMovementEnd", 0))
	var age := _lunge_age(stage)
	if age < start or age >= end or end <= start: return Vector2.ZERO
	var distance := float(stage.get("additionalMovementBaseDistance", 0)) * 26
	return Vector2.from_angle(actor.facing + deg_to_rad(float(stage.get("additionalMovementDirection", 0)))) * distance / (end - start)

func current_stage() -> Dictionary:
	if not special_stage.is_empty(): return special_stage
	if combo < 0: return {}
	var stages: Array = active_weapons[combo_slot].combos
	if combo < stages.size(): return stages[combo]
	return plans[combo_slot].charged_release if combo == stages.size() else plans[combo_slot].charge_stage

func _update_lock(index: int, delta: float) -> void:
	var duration := float(lock_seconds[index])
	if duration <= 0: return
	var w := weapon(index)
	if damage_blocked(index) or actor.guarding or actor.stun_remaining > 0 or reloads[index] > 0 or index == actor.slot and switch_remaining > 0:
		lock_targets[index] = null; lock_progress[index] = 0.0; return
	var world := actor.get_parent() as WarBattleWorld
	if world == null: return
	if world.strategic != null and world.strategic.jammed(actor.position):
		lock_targets[index] = null
		lock_progress[index] = 0.0
		return
	var point: Vector2 = actor.order_target
	var radius := Launcher.GUIDED_AIM_RADIUS / maxf(0.1, actor.order_zoom)
	const Modules = preload("res://scripts/core/weapon_modules.gd")
	var bits := Modules.kind(w)=="bits"
	var best := INF
	var target = null
	var origin := actor.position
	var team := actor.team
	var local := actor.is_player
	var bot := not local and actor.owner_peer == 0
	var reach := float(w.tuning.get("range", 1500)) * Launcher.GUIDED_LOCK_SCALE if bot else INF
	world.spatial.query_into(lock_candidates, point, radius)
	for other in lock_candidates:
		if other.team == team or other.awaiting_deployment or (local and other.fog_hidden): continue
		# Only candidates nearer to the reticle than the best clear target
		# can win. Keep the original iteration order for equal distances.
		var position := other.position
		var distance := point.distance_squared_to(position)
		if distance >= best or (bot and origin.distance_to(position) > reach): continue
		if bits and not Modules.valid_lock(actor, other, w): continue
		if not actor.UnitEnvironment.can_shoot(actor, other) or not world.line_clear(origin, position): continue
		target = other
		best = distance
	if world.strategic != null and actor.is_player and not bits:
		for device in world.strategic.devices:
			if device.hp <= 0 or device.carrier != null: continue
			var distance := point.distance_squared_to(device.position)
			if distance <= radius*radius and distance < best and world.line_clear(actor.position,device.position):
				target = device
				best = distance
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
	var choices: Array = actor.model.secondary_slots
	if choices.is_empty(): return
	select_secondary(int(choices[(choices.find(actor.secondary_slot)+1)%choices.size()]))

func select_secondary(slot:int) -> void:
	if action_locked() or actor.stun_remaining > 0 or slot==actor.secondary_slot: return
	if slot not in actor.model.secondary_slots: return
	if wrist_active: interrupt_wrist()
	actor.secondary_slot = slot
	secondary_charge = 0
	secondary_charge_slot = -1
	jobs = jobs.filter(func(job): return int(job.slot) == actor.slot or job.has("station"))
	var draw_time := float(weapon(slot).get("tuning", {}).get("switchTime", 0.1))
	weapon_ready[slot] = maxf(draw_time, weapon_ready[slot])
	lock_targets[actor.secondary_slot] = null; lock_progress[actor.secondary_slot] = 0.0
	actor.feedback.emit(actor, "switchRanged", {})

func _legal_artillery_target(spec: Dictionary, target: Vector2) -> bool:
	if not target.is_finite() or target.x < 0 or target.y < 0 or target.x > Session.city.width or target.y > Session.city.height: return false
	return preload("res://scripts/core/launcher_rules.gd").mortar_in_range(spec, actor.position.distance_to(target))

# Turn with the damaged/equipped hull's actual rotation rate. No ammunition,
# cooldown or recoil is started until the barrel is lined up.
func _turn_artillery(delta: float) -> void:
	var index := aiming_artillery
	if actor.hp <= 0 or actor.stun_remaining > 0 or damage_blocked(index) or not _legal_artillery_target(weapon(index).mortar, channel_target):
		interrupt_artillery()
		return
	var goal := actor.position.angle_to_point(channel_target)
	var rate: float = actor.motor.turns[0] * (1.25 if actor.in_space else 1.0)
	if rate <= 0:
		interrupt_artillery()
		return
	actor.facing = rotate_toward(actor.facing, goal, rate * delta)
	actor.visual.rotation = actor.facing
	actor.order_aim = Vector2.from_angle(actor.facing)
	if absf(angle_difference(actor.facing, goal)) > 0.001: return
	aiming_artillery = -1
	actor.order_target = channel_target
	trigger(index)

func request_artillery(index: int, target: Vector2) -> bool:
	if index < 0 or index >= actor.weapon_ids.size(): return false
	if damage_blocked(index): return false
	var w := weapon(index)
	if not w.has("mortar") or not (index in actor.model.main_slots or index in actor.model.secondary_slots): return false
	if action_locked() or not _legal_artillery_target(w.mortar, target): return false
	actor.order_target = target
	return trigger(index)

static func beam_reserve_limit(w: Dictionary) -> int:
	if w.get("type", "") != "beam": return 0
	if w.get("category", "") == "sniper" or str(w.get("template", "")).begins_with("sniper_"): return 15
	return int({"beam_rifle_single":25,"beam_rifle_charge":25,"beam_gun_single":40,"beam_spray":40,"beam_spray_gun":40}.get(w.get("template", ""),0))

static func initial_reserve(w: Dictionary) -> int:
	if w.get("id") == TOOL_ID: return 0
	if w.has("reserveAmmo"): return maxi(0,int(w.reserveAmmo))
	var limit := beam_reserve_limit(w)
	if limit > 0: return limit
	if w.get("heat") is Dictionary and w.get("energyMode") != "hybrid": return magazine_capacity(w)
	return magazine_capacity(w) * (3 if w.has("mortar") else 5)

func reserve_capacity(index: int) -> int:
	return plans[index].reserve_limit if index >= 0 and index < plans.size() else initial_reserve(weapon(index))

# A pickup adds rounds to reserve-fed beams and magazine weapons alike.
# Leave loaded rounds, heat, reload timers and construction resources alone.
func collect_ammo_pack(preview := false) -> bool:
	var changed := false
	for i in reserves.size():
		var limit := plans[i].reserve_limit
		if i == resource_slot or limit <= int(reserves[i]) or limit <= 0: continue
		# Some legacy Vulcans and beam guns carry infiniteAmmo metadata but
		# still consume a finite reserve. The runtime slot is authoritative.
		if not plans[i].ranged or capacities[i] <= 0: continue
		if preview: return true
		reserves[i] = mini(limit, int(reserves[i]) + ceili(limit * 0.25))
		if reserves[i] == limit: supply_remainders.erase(i)
		empty_notified[i] = false
		changed = true
	return changed

func resupply(delta: float) -> void:
	supply_elapsed += delta
	var rounds := int(floor((supply_elapsed + 0.000001) / AMMO_SUPPLY_INTERVAL))
	if rounds <= 0: return
	supply_elapsed = maxf(0, supply_elapsed - rounds * AMMO_SUPPLY_INTERVAL)
	for index in range(reserves.size()):
		var plan := plans[index]
		if index == resource_slot:
			actor.ammo[index] = mini(capacities[index],actor.ammo[index] + rounds * ceili(capacities[index] / 5.0))
			continue
		var amount: float = float(supply_remainders.get(index,0.0)) + (plan.reserve_limit / 5.0 if plan.reserve_feed else capacities[index]) * rounds * 2.0
		var whole := floori(amount + 0.000001)
		reserves[index] = mini(plan.reserve_limit, int(reserves[index]) + whole)
		supply_remainders[index] = 0.0 if reserves[index] == plan.reserve_limit else amount - whole

func activate_slot(index: int) -> void:
	if not simulated_slots.has(index): simulated_slots.append(index)

# One visit per enabled slot, including weapons activated outside the loadout.
# Do not cache the arrays across frames. Snapshot recovery can replace any one.
func step_timers_script(delta: float) -> void:
	reload_candidates.clear()
	var magazine := actor.ammo
	# The native array comparisons also catch in-place ammo/heat edits on takeover.
	var cool := heats == zero_timers and locked == cold_slots
	if cool and weapon_ready == zero_timers and reloads == zero_timers and magazine == full_magazines:
		return
	for i in simulated_slots:
		if cool and weapon_ready[i] <= 0 and reloads[i] <= 0 and magazine[i] > 0: continue
		var plan := plans[i]
		if weapon_ready[i] > 0: weapon_ready[i] = 0.0 if weapon_ready[i] <= delta + 0.0000001 else weapon_ready[i] - delta
		if reloads[i] > 0:
			reloads[i] = maxf(0, reloads[i] - delta)
			if reloads[i] == 0:
				var transferred := mini(capacities[i] - int(magazine[i]), int(reserves[i]))
				magazine[i] += transferred
				reserves[i] -= transferred
				empty_notified[i] = false
				actor.feedback.emit(actor, "reloadEnd", {"slot":i})
		if plan.has_heat:
			if heats[i] != 0 or locked[i]:
				var rate := plan.hot_recovery if locked[i] else plan.recovery
				heats[i] = maxf(0, heats[i] - rate * delta)
				if heats[i] == 0: locked[i] = false
		if not plan.reserve_feed and magazine[i] <= 0 and capacities[i] > 0 and reloads[i] == 0 and reserves[i] > 0:
			reload_candidates.append(i)

# Keep column order in sync with snapshot_schema.ARSENAL_FIELDS.
func snapshot_columns() -> Array:
	var public_jobs:=[]
	const EMPTY:={}
	for job in jobs:
		public_jobs.append({"payload":{"locksActions":job.get("payload",EMPTY).get("locksActions",false)}})
	# One direct pass avoids a callable per weapon per soldier. Do not retain
	# references to live targets in the snapshot sent to worker threads.
	var locks:Array=lock_targets.duplicate()
	for i in locks.size():
		var target=locks[i]
		locks[i]=target.actor_id if target!=null and is_instance_valid(target) else -1
	return [weapon_ready.duplicate(),
		public_jobs,
		locks,
		reserves.duplicate(),
		reloads.duplicate(),
		heats.duplicate(),
		locked.duplicate(),
		lock_progress.duplicate(),
		switch_remaining,
		charge,
		charge_slot,
		secondary_charge,
		secondary_charge_slot,
		combo,
		combo_slot,
		combo_age,
		serial,
		preload("res://scripts/network/battle_codec.gd").clean(special_stage),
		counter_stance,
		channel_remaining]
