extends Node
const MAX_CONVERGENCE := deg_to_rad(10.0)
const Launcher = preload("res://scripts/core/launcher_rules.gd")
var actor: WarCombatActor
var native_kernel: RefCounted = preload("res://scripts/core/battle_backend.gd").create("WarWeaponController", "--script-weapons")
# Owner corrections may replace any one array. Mark only reference swaps.
# In-place writes are already shared with the controller.
var columns_changed := true
# The script controller and the validation switch retain the original path.
static var _compact_default := not OS.get_cmdline_user_args().has("--classic-crowd")
var compact_dispatch := _compact_default

func _bind_columns() -> void:
	native_kernel.bind_columns(actor.ammo, reserves, weapon_ready, reloads, heats, locked, empty_notified)
	columns_changed = false

# One entry per rotating mount, even on multi-barrel turrets. Each trigger
# reserves one station for its complete sequence, including post-burst reload.
class Battery:
	var stations: Array = []
	var ready_at := PackedFloat64Array()
	var cursor := 0
	var cycle: float
	var kernel: RefCounted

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
		var station := -1
		if kernel != null:
			station = kernel.next_station(ready_at, cursor, now)
		else:
			for i in stations.size():
				var candidate := (i + cursor) % stations.size()
				if ready_at[candidate] <= now + 0.000001:
					station = candidate
					break
		if station >= 0:
			ready_at[station] = now + cycle
			cursor = (station + 1) % stations.size()
		return station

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
	var bit_launcher: bool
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

	func _init(w: Dictionary, reserve: int, controller: RefCounted = null) -> void:
		reserve_limit = reserve
		charge = float(w.get("chargeSeconds", 0))
		primary_repeat = w.get("combos", []).is_empty() and Launcher.repeats(w)
		secondary_repeat = Launcher.repeats(w, true)
		bit_launcher = preload("res://scripts/core/weapon_modules.gd").kind(w) == "bits"
		if bit_launcher:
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
			battery.kernel = controller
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
		if controller != null:
			var mounts: int = w.get("muzzle", {}).get("mounts", []).size() if burst.get("fixedBarrels", false) else 0
			var channel := float(burst.get("channel", 3)) if w.get("locksActions", true) else 0.0
			var sequence: Array = controller.compile_sequence(count, interval, windup, recovery,
				float(tuning.get("interval", 0.5)), schedule, mounts, w.has("mortar"), channel)
			cooldown = sequence[0]
			artillery_start = sequence[1]
			offsets = sequence[2]
			fixed_barrels = sequence[3]
			return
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

var reserves: Array = []:
	set(value):
		reserves = value
		columns_changed = true
var capacities := PackedInt32Array()
const TOOL_ID := "Common_MultiTool"
var resource_slot := -1
var simulated_slots := PackedInt32Array()
var _clock_plan_dirty := true
var _thermal_slots := PackedInt32Array()
var _magazine_slots := PackedInt32Array()
var sensor_reach := 0.0
var lock_seconds := PackedFloat32Array()
var lock_candidates: Array[WarCombatActor] = []
var active_weapons: Array[Dictionary] = []
const AMMO_SUPPLY_INTERVAL := 2.0
var supply_elapsed := 0.0
var supply_remainders: Dictionary = {}
var empty_notified: Array = []:
	set(value):
		empty_notified = value
		columns_changed = true
var lock_targets: Array = []
var lock_progress: Array = []
var switch_remaining := 0.0
# Value sentinels, never aliases of the state replaced by network corrections.
var zero_timers: Array = []
var cold_slots: Array = []
var full_magazines: Array = []
# Every reloadable magazine in this sentinel is positive. A zero count in a live
# magazine therefore always forces a scan, including after in-place corrections.
var _loaded_columns: Array = []
var _recent_timer := -1
var _thermal_possible := false
var weapon_ready: Array = []:
	set(value):
		weapon_ready = value
		columns_changed = true
var reloads: Array = []:
	set(value):
		reloads = value
		columns_changed = true
var heats: Array = []:
	set(value):
		heats = value
		columns_changed = true
var locked: Array = []:
	set(value):
		locked = value
		columns_changed = true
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
	if native_kernel != null: native_kernel.reset_loadout(self, count)
	_free_jobs.clear()
	simulated_slots.clear()
	_clock_plan_dirty = true
	_thermal_possible = false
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
		var plan := SlotPlan.new(w, initial_reserve(w), native_kernel)
		_thermal_possible = _thermal_possible or plan.has_heat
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
		if native_kernel != null:
			native_kernel.define_slot(index, capacities[index], plan.reserve_limit, plan.reserve_feed,
				plan.has_heat, plan.reload_time, plan.ranged,
				plan.charge, plan.cooldown, plan.primary_repeat, plan.secondary_repeat, plan.wrist,
				plan.offsets.size() == 1 and plan.offsets[0] == 0.0)
			if not plan.ranged:
				native_kernel.define_melee(index, w.combos, plan.charged_release, plan.charge_stage,
					float(w.get("meleeMotion", {}).get("lungeDuration", NAN)), float(w.get("boostLungeSpeedPercent", 50)))
		weapon_ready.append(0.0); reloads.append(0.0); heats.append(0.0); locked.append(false); barrels.append(0)
		actor.ammo.append(0 if plan.reserve_feed else capacities[index]); reserves.append(plan.reserve_limit); empty_notified.append(false)
		w["locksActions"] = bool(w.get("locksActions", w.has("mortar")))
	zero_timers = weapon_ready.duplicate()
	cold_slots = locked.duplicate()
	full_magazines = actor.ammo.duplicate()
	_loaded_columns = full_magazines.duplicate()
	_recent_timer = -1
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
	# This also runs for AI scoring and every round of a burst. Most
	# actors have no broken mounts. Read the active mode, never a cached
	# intact-shield requirement from a previous mode or loadout.
	if actor.sfs_unit.is_empty() and actor.shield_hp > 0 and actor.broken_parts.is_empty(): return false
	var w := active_weapons[index] if index >= 0 and index < active_weapons.size() else weapon(index)
	if not actor.sfs_unit.is_empty() and w.has("mortar"): return true
	if actor.shield_hp <= 0 and w.get("requiresIntactShield", false): return true
	if actor.broken_parts.is_empty(): return false
	const NO_PARTS := []
	for part in w.get("requiredParts", NO_PARTS):
		if actor.broken_parts.has(part): return true
	var alternatives: Array = w.get("anyParts", NO_PARTS)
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
	if damage_blocked(index): return
	if native_kernel != null:
		if columns_changed: _bind_columns()
		if not native_kernel.begin_reload(index, charge_slot, secondary_charge_slot): return
	else:
		if plans[index].reserve_feed or capacities[index] <= 0: return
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
	if switch_remaining != 0: switch_remaining = maxf(0, switch_remaining - delta)
	if artillery_slot >= 0:
		artillery_age += delta
		if artillery_age >= float(weapon(artillery_slot).mortar.channel) or actor.hp <= 0 or actor.stun_remaining > 0:
			artillery_slot = -1; actor.visual.attack_clip = ""; actor.visual.pose_valid = false
	if channel_remaining != 0: channel_remaining = maxf(0, channel_remaining - delta)
	var main := actor.slot
	var offhand := actor.secondary_slot
	if lock_seconds[main] > 0: _update_lock(main, delta)
	if offhand >= 0 and lock_seconds[offhand] > 0: _update_lock(offhand, delta)
	var main_before: float = weapon_ready[main] if actor.order_fire and primary_held else 0.0
	var sub_before: float = weapon_ready[offhand] if offhand >= 0 and actor.order_secondary and secondary_held else 0.0
	step_timers_script(delta)
	if actor.cargo != null: return
	# No edge or job is due on an unchanged primary hold. The timers above
	# still update every slot and the public HUD / network columns stay live.
	if native_kernel != null and actor.order_fire and primary_held and weapon_ready[main] > 0 \
			and not actor.order_secondary and not secondary_held and not wrist_active \
			and plans[main].charge <= 0 and actor.stun_remaining <= 0 and aiming_artillery < 0 \
			and reload_candidates.is_empty() and not attacking():
		actor.publish_weapon_state()
		return
	if compact_dispatch and native_kernel != null and not actor.order_fire and not primary_held and offhand >= 0 \
			and actor.order_secondary and secondary_held and weapon_ready[offhand] > 0 \
			and not plans[offhand].wrist and plans[offhand].charge <= 0 and actor.stun_remaining <= 0 \
			and aiming_artillery < 0 and reload_candidates.is_empty() and not attacking():
		actor.publish_weapon_state()
		return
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
				var next: float = job.remaining - delta
				job.remaining = next
				if next <= 0:
					_emit(job.slot, job.payload, job.get("station", -1), job.get("round_index", 0))
					jobs.remove_at(index)
					job.clear()
					_free_jobs.append(job)
		for i in reload_candidates:
			if actor.ammo[i] <= 0 and reloads[i] <= 0 and reserves[i] > 0: reload_weapon(i)
		if native_kernel != null:
			if actor.order_fire or actor.order_secondary or primary_held or secondary_held or charge_slot >= 0 or secondary_charge_slot >= 0:
				_managed_input(delta, main_before, sub_before)
		else:
			_script_input(delta, main_before, sub_before)
	primary_held = actor.order_fire and not wrist_active
	secondary_held = actor.order_secondary
	actor.publish_weapon_state()

enum InputAction { WRIST = 1, PRIMARY_CHARGE = 2, PRIMARY_FIRE = 4, BUFFER = 8, SECONDARY_CHARGE = 16, SECONDARY_FIRE = 32 }
enum ChargeAction { KEEP = -1, CANCEL = -2, RELEASE = -3, FULL = -4 }
enum TriggerState { BLOCKED, READY, EMPTY }

func _managed_input(delta: float, main_before: float, sub_before: float) -> void:
	var main := actor.slot
	var sub := actor.secondary_slot
	# A held charge has already been routed. Continue that single channel
	# until another hand, an interruption or a release requires arbitration.
	if not wrist_active and actor.order_fire and not actor.order_secondary and not secondary_held and secondary_charge_slot < 0:
		if plans[main].charge > 0:
			_step_charge(main, delta, false)
			return
		if primary_held and weapon_ready[main] > 0: return
		if compact_dispatch and main != resource_slot and plans[main].ranged and not plans[main].wrist and charge_slot < 0:
			_single_round(main, false, primary_held, main_before, delta)
			return
	elif not actor.order_fire and not primary_held and charge_slot < 0 and sub >= 0 and actor.order_secondary and not plans[sub].wrist:
		if plans[sub].charge > 0:
			_step_charge(sub, delta, true)
			return
		if secondary_held and weapon_ready[sub] > 0: return
		if compact_dispatch and sub != resource_slot and plans[sub].ranged and secondary_charge_slot < 0 and not wrist_active:
			_single_round(sub, true, secondary_held, sub_before, delta)
			return
	var wrist_auto: bool = sub >= 0 and plans[sub].wrist and secondary_held and active_weapons[sub].get("fireMode") == "auto"
	var actions: int = native_kernel.input_actions(main, sub, actor.order_fire, actor.order_secondary,
		primary_held, secondary_held, charge_slot, secondary_charge_slot, weapon_ready[main] <= 0,
		sub >= 0 and weapon_ready[sub] <= 0, combo_slot if melee_active() else -1, wrist_auto)
	if actions & InputAction.WRIST: trigger(sub)
	if not wrist_active:
		if actions & InputAction.PRIMARY_CHARGE:
			_step_charge(main, delta, false)
		elif actions & InputAction.PRIMARY_FIRE:
			_fire_held(main, main_before, delta)
		elif actions & InputAction.BUFFER:
			combo_buffered = true
	if actions & InputAction.SECONDARY_CHARGE:
		_step_charge(sub, delta, true)
	elif actions & InputAction.SECONDARY_FIRE and actor.order_secondary:
		_fire_held(sub, sub_before, delta)

# Ordinary single-hand presses do not need the general two-hand action mask,
# a separate carry lookup and a third native eligibility call. Keep dispatch
# and all side effects in the same order as trigger(), including dry fire.
func _single_round(index: int, secondary: bool, held: bool, previous: float, delta: float) -> void:
	if columns_changed: _bind_columns()
	var result: float = native_kernel.single_round(index, secondary, held, previous, delta, switch_remaining)
	if result == ROUND_IGNORE: return
	activate_slot(index)
	if result == ROUND_BLOCKED or actor.hp <= 0 or actor.guarding or actor.stun_remaining > 0: return
	if melee_active() or action_locked(): return
	if _commit_trigger(index, false, active_weapons[index], result == ROUND_EMPTY) and result > 0.0:
		_continue_fire(index, result)

const ROUND_IGNORE := -1.0
const ROUND_BLOCKED := -2.0
const ROUND_EMPTY := -3.0

func _script_input(delta: float, main_before: float, sub_before: float) -> void:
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

func _step_charge(index: int, delta: float, offhand: bool) -> void:
	var plan := plans[index]
	var down: bool = actor.order_secondary if offhand else actor.order_fire
	var slot := secondary_charge_slot if offhand else charge_slot
	var elapsed := secondary_charge if offhand else charge
	if native_kernel != null:
		# A held ranged trigger cannot change charge during a thermal lock
		# or reload. Release must still reach the controller immediately.
		if down and plan.ranged and (locked[index] or weapon_ready[index] > 0 or reloads[index] > 0): return
		if columns_changed: _bind_columns()
		var result: float = native_kernel.charge_input(index, slot, elapsed, delta, down,
			melee_active(), actor.guarding, actor.hp <= 0, not plan.ranged and action_locked(),
			damage_blocked(index), not down and weapon(index).has("irradiation"))
		if result == ChargeAction.KEEP: return
		if result < 0:
			# Trigger reads the old elapsed time to resume a charged melee clip.
			if result != ChargeAction.CANCEL: trigger(index, result == ChargeAction.FULL)
			slot = -1
			elapsed = 0.0
		else:
			if slot != index:
				actor.feedback.emit(actor, "chargeStart", {"slot":index})
				slot = index
				elapsed = 0.0
			if elapsed < plan.charge and result >= plan.charge:
				actor.feedback.emit(actor, "chargeReady", {"slot":index})
			elapsed = result
	else:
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
	if native_kernel != null:
		if previous > 0.0: carry = native_kernel.carry_time(index, previous, delta, switch_remaining)
	else:
		if previous > 0.0 and previous <= plan.cooldown and plan.ranged and plan.offsets.size() == 1 and plan.offsets[0] == 0.0 and switch_remaining <= 0.0:
			carry = clampf(delta - previous, 0.0, 0.1)
	if trigger(index) and carry > 0.0: _continue_fire(index, carry)

func _continue_fire(index: int, carry: float) -> void:
	while carry > 0.0 and weapon_ready[index] > 0.0:
		var remaining: float = weapon_ready[index] - carry
		weapon_ready[index] = maxf(0.0, remaining)
		if remaining > 0.0 or not trigger(index): return
		carry = -remaining

func trigger(index: int, charged: bool = false) -> bool:
	activate_slot(index)
	if action_locked() or melee_active(): return false
	var w := weapon(index)
	var empty: bool
	if native_kernel != null:
		if columns_changed: _bind_columns()
		var eligibility: int = native_kernel.trigger_state(index, index == actor.slot, wrist_active,
			charge_slot >= 0, not jobs.is_empty(), actor.hp <= 0 or actor.stun_remaining > 0 or actor.guarding or channel_remaining > 0,
			index == resource_slot)
		if eligibility == TriggerState.BLOCKED: return false
		empty = eligibility == TriggerState.EMPTY
	else:
		if plans[index].wrist:
			if charge_slot >= 0 or not jobs.is_empty(): return false
		elif index == actor.slot and wrist_active: return false
		if actor.hp <= 0 or actor.stun_remaining > 0 or actor.guarding or channel_remaining > 0 or weapon_ready[index] > 0 or reloads[index] > 0 or locked[index]: return false
		empty = index != resource_slot and capacity(index) > 0 and actor.ammo[index] <= 0 and not (plans[index].reserve_feed and reserves[index] > 0)
	return _commit_trigger(index, charged, w, empty)

func _commit_trigger(index: int, charged: bool, w: Dictionary, empty: bool) -> bool:
	const Modules = preload("res://scripts/core/weapon_modules.gd")
	if damage_blocked(index) or Modules.blocked(w,actor) or w.get("placeholder", false) or w.id == "none": return false
	var delivery := Modules.kind(w) if w.has("delivery") else ""
	if delivery == "bits":
		if not Modules.valid_lock(actor,guided_target(index),w): return false
		if actor.get_parent().projectile_system.modules.busy(actor,w.id): return false
	if delivery == "sonar" and not (actor.over_water or actor.submerged): return false
	if empty:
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
	if w.has("counter") and w.counter.get("enabled", false) and w.counter.get("active", false):
		counter_stance = true; actor.visual.state_clip = "Common_Guard_A_L"; return true
	if w.has("combos") and not w.combos.is_empty():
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
	_recent_timer = index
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
	const EMPTY_MUZZLE := {}
	const EMPTY_MOUNTS := []
	var muzzle: Dictionary = weapon.get("muzzle", EMPTY_MUZZLE)
	if not muzzle.get("mounts", EMPTY_MOUNTS).is_empty():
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
	if native_kernel != null:
		if columns_changed: _bind_columns()
		var thermal = payload.get("heat")
		if not native_kernel.discharge(index, float(thermal.get("perShot", 30)) if thermal is Dictionary else NAN): return
		if compact_dispatch and actor.ammo[index] > 0:
			_loaded_columns[index] = actor.ammo[index]
	else:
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

enum MeleeAction { HIT = 1, CHAIN = 2, FINISH = 4 }

func _step_melee(delta: float) -> void:
	if not melee_active(): return
	if damage_blocked(combo_slot):
		cancel_broken_weapons()
		return
	actor.invulnerable = 0
	combo_age += delta
	var w := active_weapons[combo_slot]
	var actions := -1
	if native_kernel != null and special_stage.is_empty():
		actions = native_kernel.melee_actions(combo_slot, combo, combo_age, combo_buffered)
	if actions < 0:
		var stage := current_stage()
		actions = MeleeAction.HIT if combo_age >= float(stage.get("hitStart", 0.24)) and combo_age <= float(stage.get("hitEnd", 0.44)) else 0
		if special_stage.is_empty() and combo_buffered and not stage.has("chargeReleaseTime") and combo + 1 < w.combos.size() and combo_age >= float(stage.get("hitEnd", 0.4)) + 0.08:
			actions |= MeleeAction.CHAIN
		elif combo_age >= float(stage.get("animationDuration", 1.2)):
			actions |= MeleeAction.FINISH
	if actions & MeleeAction.HIT:
		actor.fired.emit(actor, actor.position, Vector2.from_angle(actor.body_facing()), melee_payload)
	if actions & MeleeAction.CHAIN:
		_begin_melee(combo_slot, combo + 1)
	elif actions & MeleeAction.FINISH:
		var stage := current_stage()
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

func _strike_vector(angle: float, distance: float, duration: float) -> Vector2:
	return Vector2.from_angle(angle) * distance / duration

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
	if actor.guarding or actor.stun_remaining > 0 or reloads[index] > 0 or index == actor.slot and switch_remaining > 0 or damage_blocked(index):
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
	var w := active_weapons[index]
	var bits := plans[index].bit_launcher
	var best := INF
	var target = null
	var origin := actor.position
	var team := actor.team
	var local := actor.is_player
	var bot := not local and actor.owner_peer == 0
	var reach := float(w.tuning.get("range", 1500)) * Launcher.GUIDED_LOCK_SCALE if bot else INF
	var blocked: WarCombatActor
	if not bits and actor.relief == null:
		target = world.spatial.nearest_lock(actor, point, radius, reach)
		if target != null:
			if world.line_clear(origin, target.position):
				best = point.distance_squared_to(target.position)
			elif native_kernel != null and world.spatial.native_grid != null and world.spatial.decisions == null:
				target = world.spatial.native_grid.visible_alternative(world, origin, team, local, point, radius, reach, target)
				if target != null: best = point.distance_squared_to(target.position)
			else:
				blocked = target
				target = null
	# A blocked nearest candidate, height differences or bit launchers
	# require a visibility test on each improving candidate.
	if blocked != null or bits or actor.relief != null:
		world.spatial.query_into(lock_candidates, point, radius)
		for other in lock_candidates:
			if other == blocked or other.team == team or other.awaiting_deployment or (local and other.fog_hidden): continue
			var position := other.position
			var distance := point.distance_squared_to(position)
			if distance >= best or (bot and origin.distance_to(position) > reach): continue
			if bits:
				# valid_lock already checks both height and line of sight.
				if not Modules.valid_lock(actor, other, w): continue
			elif not actor.UnitEnvironment.can_shoot(actor, other) or not world.line_clear(origin, position): continue
			target = other
			best = distance
			if best == 0.0: break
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
	if native_kernel != null:
		if columns_changed: _bind_columns()
		return native_kernel.pickup(preview, resource_slot, supply_remainders)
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
	if native_kernel != null:
		if columns_changed: _bind_columns()
		native_kernel.supply(rounds, resource_slot, supply_remainders)
		return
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
	if not simulated_slots.has(index):
		simulated_slots.append(index)
		_clock_plan_dirty = true

# Keep the native Godot Array storage in place. For ordinary ticks these
# columns only need a decrement. Route discrete transitions to the controller.
func step_timers_script(delta: float) -> void:
	reload_candidates.clear()
	var hot := (native_kernel == null or _thermal_possible and (_clock_plan_dirty or not _thermal_slots.is_empty())) and (heats != zero_timers or locked != cold_slots)
	var delayed := weapon_ready != zero_timers
	var loading := reloads != zero_timers
	var magazine := actor.ammo
	var partial := magazine != (_loaded_columns if compact_dispatch and native_kernel != null and not loading else full_magazines)
	if not hot and not delayed and not loading and not partial: return
	if native_kernel != null and not loading:
		# No reloadEnd callbacks can observe intermediate results. Advance
		# the enabled columns together and preserve the candidate order.
		if delayed:
			# Array.count executes in the engine. The hint alone is never
			# trusted because a remote snapshot can change any timer in place.
			if compact_dispatch and _recent_timer >= 0 and weapon_ready[_recent_timer] > 0 \
					and weapon_ready.count(0.0) == weapon_ready.size() - 1:
				var remaining: float = weapon_ready[_recent_timer]
				weapon_ready[_recent_timer] = 0.0 if remaining <= delta + 0.0000001 else remaining - delta
			else:
				for i in simulated_slots:
					var remaining: float = weapon_ready[i]
					if remaining > 0: weapon_ready[i] = 0.0 if remaining <= delta + 0.0000001 else remaining - delta
		if hot or partial:
			if _clock_plan_dirty:
				var selected: Array = native_kernel.clock_plan(simulated_slots)
				_thermal_slots = selected[0]
				_magazine_slots = selected[1]
				_clock_plan_dirty = false
			if hot:
				for i in _thermal_slots:
					if heats[i] == 0 and not locked[i]: continue
					var rate := plans[i].hot_recovery if locked[i] else plans[i].recovery
					heats[i] = maxf(0, heats[i] - rate * delta)
					if heats[i] == 0: locked[i] = false
			if partial:
				for i in _magazine_slots:
					if magazine[i] <= 0:
						if reserves[i] > 0: reload_candidates.append(i)
					elif compact_dispatch:
						_loaded_columns[i] = magazine[i]
		return
	for i in simulated_slots:
		if delayed:
			var remaining: float = weapon_ready[i]
			if remaining > 0: weapon_ready[i] = 0.0 if remaining <= delta + 0.0000001 else remaining - delta
		if loading and reloads[i] > 0:
			reloads[i] = maxf(0, reloads[i] - delta)
			if reloads[i] == 0:
				if native_kernel != null:
					if columns_changed: _bind_columns()
					native_kernel.complete_reload(i)
				else:
					var transferred := mini(capacities[i] - int(magazine[i]), int(reserves[i]))
					magazine[i] += transferred
					reserves[i] -= transferred
					empty_notified[i] = false
				actor.feedback.emit(actor, "reloadEnd", {"slot":i})
		if hot and (heats[i] != 0 or locked[i]) and plans[i].has_heat:
			var rate := plans[i].hot_recovery if locked[i] else plans[i].recovery
			heats[i] = maxf(0, heats[i] - rate * delta)
			if heats[i] == 0: locked[i] = false
		if partial and magazine[i] <= 0 and capacities[i] > 0 and reserves[i] > 0 and reloads[i] == 0 and not plans[i].reserve_feed:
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
