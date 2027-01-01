extends Node
const MAX_CONVERGENCE := deg_to_rad(10.0)
const Launcher = preload("res://scripts/core/launcher_rules.gd")
var actor: WarCombatActor
var native_kernel: RefCounted = preload("res://scripts/core/battle_backend.gd").required("WarWeaponController")
# Stable read view from WarWeaponController.Storage. The C# row owns all
# writes, including corrections, and updates the view at each changed field.
var _display: Array = native_kernel.presentation
enum Display { SWITCH_REMAINING, CHANNEL_REMAINING, CHARGE, SECONDARY_CHARGE, ARTILLERY_SLOT, AIMING_ARTILLERY, CHARGE_SLOT, SECONDARY_CHARGE_SLOT, COMBO, COMBO_SLOT, PRIMARY_HELD, SECONDARY_HELD, WRIST_ACTIVE, COMBO_BUFFERED, COUNTER_STANCE, PENDING }
# The kernel owns these columns until a script obtains an Array reference.
# A retained alias may be edited at any later tick, even inside a signal.
enum Column { READY = 1, RELOAD = 2, HEAT = 4, LOCKED = 8, AMMO = 16, RESERVE = 32 }
const ALL_COLUMNS := 63
var _exposed := ALL_COLUMNS

func _observe_column(bit: int) -> void:
	_exposed |= bit
	native_kernel.observe_column(bit)

func observe_ammo() -> void:
	if not (_exposed & Column.AMMO): _observe_column(Column.AMMO)

var columns_changed := true:
	set(value):
		if value and not columns_changed: native_kernel.invalidate_columns()
		columns_changed = value

func _bind_columns() -> void:
	# Internal reference wiring alone does not publish arrays to callers.
	var exposed := _exposed
	_exposed = ALL_COLUMNS
	native_kernel.bind_columns(actor.ammo, reserves, weapon_ready, reloads, heats, locked, empty_notified)
	_exposed = exposed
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
		var station: int = kernel.next_station(ready_at, cursor, now)
		if station >= 0:
			ready_at[station] = now + cycle
			cursor = (station + 1) % stations.size()
		return station

	func barrel(station: int, round_index: int) -> int:
		var barrels: Array = stations[station]
		return barrels[round_index % barrels.size()]

var battery_clock: float:
	get: return native_kernel.battery_clock
	set(value): native_kernel.battery_clock = value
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
		# Editor previews can compile an isolated slot without a live actor.
		if controller == null: controller = preload("res://scripts/core/battle_backend.gd").required("WarWeaponController")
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
		var mounts: int = w.get("muzzle", {}).get("mounts", []).size() if burst.get("fixedBarrels", false) else 0
		var channel := float(burst.get("channel", 3)) if w.get("locksActions", true) else 0.0
		var sequence: Array = controller.compile_sequence(count, interval, windup, recovery,
			float(tuning.get("interval", 0.5)), schedule, mounts, w.has("mortar"), channel)
		cooldown = sequence[0]
		artillery_start = sequence[1]
		offsets = sequence[2]
		fixed_barrels = sequence[3]

var plans: Array[SlotPlan] = []
var reload_candidates: PackedInt32Array:
	get: return native_kernel.reload_queue()
var _free_jobs: Array[Dictionary] = []

var reserves: Array = []:
	get:
		if not (_exposed & Column.RESERVE): _observe_column(Column.RESERVE)
		return reserves
	set(value):
		if not (_exposed & Column.RESERVE): _observe_column(Column.RESERVE)
		reserves = value
		columns_changed = true
var capacities := PackedInt32Array()
const TOOL_ID := "Common_MultiTool"
var resource_slot := -1
var simulated_slots := PackedInt32Array()
var sensor_reach := 0.0
var lock_seconds := PackedFloat32Array()
var lock_candidates: Array[WarCombatActor] = []
var active_weapons: Array[Dictionary] = []
const AMMO_SUPPLY_INTERVAL := 2.0
var supply_elapsed: float:
	get: return native_kernel.supply_elapsed
	set(value): native_kernel.supply_elapsed = value
var supply_remainders: Dictionary = {}
var empty_notified: Array = []:
	set(value):
		empty_notified = value
		columns_changed = true
var lock_targets: Array = []
var lock_progress: Array = []
var switch_remaining: float:
	get: return _display[Display.SWITCH_REMAINING]
	set(value): native_kernel.switch_remaining = value
var full_magazines: Array = []
var weapon_ready: Array = []:
	get:
		if not (_exposed & Column.READY): _observe_column(Column.READY)
		return weapon_ready
	set(value):
		if not (_exposed & Column.READY): _observe_column(Column.READY)
		weapon_ready = value
		columns_changed = true
var reloads: Array = []:
	get:
		if not (_exposed & Column.RELOAD): _observe_column(Column.RELOAD)
		return reloads
	set(value):
		if not (_exposed & Column.RELOAD): _observe_column(Column.RELOAD)
		reloads = value
		columns_changed = true
var heats: Array = []:
	get:
		if not (_exposed & Column.HEAT): _observe_column(Column.HEAT)
		return heats
	set(value):
		if not (_exposed & Column.HEAT): _observe_column(Column.HEAT)
		heats = value
		columns_changed = true
var locked: Array = []:
	get:
		if not (_exposed & Column.LOCKED): _observe_column(Column.LOCKED)
		return locked
	set(value):
		if not (_exposed & Column.LOCKED): _observe_column(Column.LOCKED)
		locked = value
		columns_changed = true
var barrels: Array = []
# The display entry is a boolean for an internal queue and the actual Array
# once an editor or a network listener retains a writable alias.
var jobs: Array:
	get:
		var view = _display[Display.PENDING]
		return view if view is Array else native_kernel.jobs
	set(value): native_kernel.jobs = value

func has_pending() -> bool:
	var view = _display[Display.PENDING]
	return not view.is_empty() if view is Array else view

# A writable jobs reference belongs to an actual reader (editor or snapshot).
# Interrupts only need to clear the existing representation.
func clear_pending() -> void:
	native_kernel.clear_pending()

func first_pending() -> Dictionary:
	var view = _display[Display.PENDING]
	if view is Array: return {} if view.is_empty() else view[0]
	return native_kernel.first_pending()

var primary_held: bool:
	get: return _display[Display.PRIMARY_HELD]
	set(value): native_kernel.primary_held = value
var wrist_active: bool:
	get: return _display[Display.WRIST_ACTIVE]
	set(value): native_kernel.wrist_active = value
var stream_heading: float:
	get: return native_kernel.stream_heading
	set(value): native_kernel.stream_heading = value
var secondary_held: bool:
	get: return _display[Display.SECONDARY_HELD]
	set(value): native_kernel.secondary_held = value
var secondary_charge: float:
	get: return _display[Display.SECONDARY_CHARGE]
	set(value): native_kernel.secondary_charge = value
var secondary_charge_slot: int:
	get: return _display[Display.SECONDARY_CHARGE_SLOT]
	set(value): native_kernel.secondary_charge_slot = value
var charge: float:
	get: return _display[Display.CHARGE]
	set(value): native_kernel.charge = value
var charge_slot: int:
	get: return _display[Display.CHARGE_SLOT]
	set(value): native_kernel.charge_slot = value
var combo: int:
	get: return _display[Display.COMBO]
	set(value): native_kernel.combo = value
var combo_slot: int:
	get: return _display[Display.COMBO_SLOT]
	set(value): native_kernel.combo_slot = value
var combo_age: float:
	get: return native_kernel.combo_age
	set(value): native_kernel.combo_age = value
var combo_buffered: bool:
	get: return _display[Display.COMBO_BUFFERED]
	set(value): native_kernel.combo_buffered = value
var melee_payload: Dictionary = {}:
	set(value):
		melee_payload = value
		native_kernel.melee_payload = value
var serial := 0
var special_stage: Dictionary = {}:
	set(value):
		special_stage = value
		native_kernel.special_stage = value
var counter_stance: bool:
	get: return _display[Display.COUNTER_STANCE]
	set(value): native_kernel.counter_stance = value
var aiming_artillery: int:
	get: return _display[Display.AIMING_ARTILLERY]
	set(value): native_kernel.aiming_artillery = value
var artillery_slot: int:
	get: return _display[Display.ARTILLERY_SLOT]
	set(value): native_kernel.artillery_slot = value
var artillery_age: float:
	get: return native_kernel.artillery_age
	set(value): native_kernel.artillery_age = value
var channel_remaining: float:
	get: return _display[Display.CHANNEL_REMAINING]
	set(value): native_kernel.channel_remaining = value
var channel_target: Vector2:
	get: return native_kernel.channel_target
	set(value): native_kernel.channel_target = value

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
	_exposed = ALL_COLUMNS
	stream_heading = INF
	resource_slot = actor.weapon_ids.find(TOOL_ID)
	var count: int = actor.model.weapons.size()
	weapon_ready = []; reloads = []; heats = []; locked = []; barrels = []; actor.ammo = []; reserves = []; empty_notified = []; supply_remainders.clear()
	capacities.resize(count); lock_seconds.resize(count)
	active_weapons.assign(actor.model.weapons)
	plans.resize(count)
	native_kernel.reset_loadout(self, count, actor.state_kernel, resource_slot)
	_free_jobs.clear()
	native_kernel.bind_triggers(active_weapons, _free_jobs)
	simulated_slots.clear()
	for slot in actor.model.main_slots + actor.model.secondary_slots:
		if not simulated_slots.has(int(slot)): simulated_slots.append(int(slot))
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
		native_kernel.define_slot(index, capacities[index], plan.reserve_limit, plan.reserve_feed,
			plan.has_heat, plan.reload_time, plan.ranged,
			plan.charge, plan.cooldown, plan.primary_repeat, plan.secondary_repeat, plan.wrist,
			plan.offsets.size() == 1 and plan.offsets[0] == 0.0, plan.recovery, plan.hot_recovery)
		native_kernel.define_handling(index, w.get("fireMode") == "auto", w.has("irradiation"),
			lock_seconds[index] > 0, float(w.get("mortar", {}).get("channel", 3.0)),
			float(w.get("recovery", w.get("tuning", {}).get("interval", 0.75))), not plan.charge_stage.is_empty(),
			not plan.fixed_barrels.is_empty())
		native_kernel.define_order(index, _ordered_weapon(w), plan.ranged)
		if not plan.ranged:
			native_kernel.define_melee(index, w.combos, plan.charged_release, plan.charge_stage,
				float(w.get("meleeMotion", {}).get("lungeDuration", NAN)), float(w.get("boostLungeSpeedPercent", 50)))
		weapon_ready.append(0.0); reloads.append(0.0); heats.append(0.0); locked.append(false); barrels.append(0)
		actor.ammo.append(0 if plan.reserve_feed else capacities[index]); reserves.append(plan.reserve_limit); empty_notified.append(false)
		w["locksActions"] = bool(w.get("locksActions", w.has("mortar")))
		var immediate: bool = w.has("mortar") or w.get("type") == "welder"
		var ordinary: bool = plan.ranged and plan.battery == null and not immediate and not plan.wrist \
			and plan.charge <= 0 and lock_seconds[index] <= 0 and not w.has("delivery") \
			and not w.has("counter") and not w.has("irradiation") and not w.get("placeholder", false) \
			and w.get("id") != "none" and w.get("id") != TOOL_ID and float(w.get("stopToFireDuration",0)) <= 0 \
			and not preload("res://scripts/core/weapon_modules.gd").blocked(w,actor)
		var clip: String = w.clip if w.get("clip") is String else ""
		var duration: float = float(actor.model.get("animations",{}).get(clip,{}).get("duration",0.5)) if not clip.is_empty() else 0.5
		native_kernel.define_burst(index, plan.offsets, immediate, ordinary, clip, duration)
	full_magazines = actor.ammo.duplicate()
	_bind_columns()
	native_kernel.seal_loadout(simulated_slots)
	_exposed = 0
	# Only an equipped sniper or mortar extends AI sight. Rebuild with the
	# loadout, including form changes, rather than scanning it per target.
	sensor_reach = 0.0
	for index in simulated_slots:
		var plan := plans[index]
		if plan.sniper or active_weapons[index].has("mortar"):
			sensor_reach = maxf(sensor_reach, plan.max_range)
	lock_targets.resize(count); lock_targets.fill(null); lock_progress.resize(count); lock_progress.fill(0.0)
	clear_pending(); special_stage = {}; melee_payload = {}; channel_target = Vector2.ZERO

const Modes = preload("res://scripts/core/cannon_modes.gd")

func cycle_mode(index:int) -> bool:
	if index<0 or index>=active_weapons.size() or index!=actor.slot and index!=actor.secondary_slot: return false
	var w := active_weapons[index]
	if not Modes.supports(w): return false
	active_weapons[index] = Modes.switch(w,actor.model.weapons[index])
	native_kernel.define_order(index, _ordered_weapon(active_weapons[index]), plans[index].ranged)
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
	return has_pending() or combo >= 0 or charge_slot >= 0 or secondary_charge_slot >= 0
func channeling() -> bool:
	return channel_remaining > 0 or (has_pending() and native_kernel.channeling())
# These can change another seat before that seat moves. Ordinary bullets
# resolve in the projectile phase and stay in the wide roster batch.
func _ordered_weapon(w: Dictionary) -> bool:
	var projectile = w.get("projectile")
	var delivery = w.get("delivery")
	return w.get("type") in ["melee","welder"] or w.has("melee_stage") or not w.get("combos", []).is_empty() \
		or w.has("counter") or w.has("irradiation") or (projectile is Dictionary and projectile.has("tether")) \
		or (delivery is Dictionary and delivery.get("kind") in ["flash","sonar","scan","chain","wire"])

func action_locked() -> bool:
	return native_kernel.blocked(not special_stage.is_empty() or not actor.clash.is_empty(), has_pending())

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
	if has_pending():
		native_kernel.cancel_wrist_rounds()
	wrist_active = false

func cancel_broken_weapons() -> void:
	if (wrist_active or actor.visual.wrist_until >= 0) and actor.broken_parts.has("leftArm" if actor.visual.wrist_barrel==0 else "rightArm"):
		interrupt_wrist()
	if artillery_slot >= 0 and damage_blocked(artillery_slot): interrupt_artillery()
	if has_pending(): native_kernel.cancel_broken_rounds()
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
	if index < 0 or index >= plans.size(): return
	var w := weapon(index)
	if w.get("disabled", false) or w.get("placeholder", false): return
	if not native_kernel.select(index, false, float(w.get("tuning", {}).get("switchTime", 0.2))): return
	actor.slot = index
	_clear_attack()
	actor.visual.attack_time = 0; actor.visual.attack_rate = 1
	activate_slot(index)
	lock_targets[index] = null; lock_progress[index] = 0.0
	actor.feedback.emit(actor, "switchMelee" if w.get("type", "") == "melee" else "switchRanged", {})

func reload_weapon(index: int = -1) -> void:
	if index < 0: index = actor.slot
	native_kernel.reload_weapon(index)

func _reload_started(index: int) -> void:
	actor.feedback.emit(actor, "reloadStart", {"slot":index})
	if columns_changed: _bind_columns()

func interrupt_artillery() -> void:
	aiming_artillery = -1
	if artillery_slot < 0: return
	artillery_slot = -1; artillery_age = 0; channel_remaining = 0; clear_pending()
	actor.visual.attack_clip = ""; actor.visual.pose_valid = false

# A symmetric wrist weapon owns the firing input through the last round.
# Dedicated alternating launchers keep their existing barrel schedule.
func wrist_busy() -> bool:
	return native_kernel.wrist_busy()

func _reload_finished(index: int) -> void:
	actor.feedback.emit(actor, "reloadEnd", {"slot":index})

func step_timers(delta: float) -> void:
	native_kernel.tick_clocks(delta)

# Standalone, editor and training callers share the roster's native entry.
func step(delta: float) -> void:
	native_kernel.advance(delta)

func _clear_attack() -> void:
	actor.visual.attack_clip = ""
	actor.visual.pose_valid = false

func _clear_special() -> void:
	special_stage = {}

func _charge_feedback(index: int, charged: bool) -> void:
	actor.feedback.emit(actor, "chargeReady" if charged else "chargeStart", {"slot":index})

func trigger(index: int, charged := false, previous := 0.0, delta := 0.0) -> bool:
	return native_kernel.trigger(index, charged, previous, delta)

# Special triggers may finish here (melee, counters, empty feedback) or
# return a prepared payload to the shared native burst scheduler.
func _commit_trigger(index: int, charged: bool, empty: bool) -> Variant:
	var w := weapon(index)
	const Modules = preload("res://scripts/core/weapon_modules.gd")
	if Modules.blocked(w,actor) or w.get("placeholder", false) or w.id == "none": return false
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
	if stop_duration > channel_remaining: channel_remaining = stop_duration
	if charged:
		shot = preload("res://scripts/core/developer_weapon_rules.gd").charged_weapon(shot)
	if actor.order_scoped and shot.get("projectile", {}).has("scopedSpreadAngle"):
		if not charged: shot.projectile = shot.projectile.duplicate()
		shot.projectile.spreadAngle = float(shot.projectile.scopedSpreadAngle)
	weapon_ready[index] = maxf(plan.cooldown, channel_remaining)
	var clip = shot.get("clip")
	if not plans[index].wrist and clip is String and not clip.is_empty(): actor.visual.play_attack(clip)
	return [shot, station, plan.offsets, is_mortar or w.get("type") == "welder",
		not plan.fixed_barrels.is_empty(), plan.charge > 0]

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

func _emit(index: int, payload: Dictionary, station: int = -1, round_index: int = 0, paid := false) -> void:
	if not paid and not native_kernel.can_discharge(index): return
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
	if not paid:
		var thermal = payload.get("heat")
		if not native_kernel.discharge(index, float(thermal.get("perShot", 30)) if thermal is Dictionary else NAN): return
	if payload.get("individualTubes", false):
		# A partially used launcher can be reloaded between volleys.
		barrels[index] = capacity(index) - native_kernel.rounds_left(index) - 1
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
	# The managed volley loop performs this check itself for prepaid shots.
	if not paid: native_kernel.finish_discharge(index)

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
	if columns_changed: _bind_columns()
	native_kernel.step_melee(delta, not special_stage.is_empty())

func _strike_hit() -> void:
	actor.fired.emit(actor, actor.position, Vector2.from_angle(actor.body_facing()), melee_payload)

func _finish_melee() -> void:
	var stage := current_stage()
	if special_stage.is_empty() and actor.visual.attack_clip == stage.get("clip", active_weapons[combo_slot].get("clip", "Common_Melee_A")):
		_clear_attack()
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

func boost_lunge_multiplier() -> float:
	if not melee_active() or not special_stage.is_empty() or not melee_payload.get("boost_lunge", false): return 1.0
	return native_kernel.lunge_multiplier(combo_slot, combo, combo_age)

func lunge_velocity() -> Vector2:
	if not melee_active(): return Vector2.ZERO
	if not special_stage.is_empty(): return native_kernel.special_velocity(special_stage, combo_age, actor.facing)
	return native_kernel.lunge_velocity(combo_slot, combo, combo_age, actor.facing)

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
			elif world.spatial.decisions == null:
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
	if target != lock_targets[index]:
		lock_progress[index] = 0.0
		lock_targets[index] = target
	if target == null:
		if lock_progress[index] != 0.0: lock_progress[index] = 0.0
		return
	var previous := float(lock_progress[index])
	if previous == 1.0: return
	lock_progress[index] = minf(1, previous + delta / duration)
	if previous < 1 and lock_progress[index] >= 1: actor.feedback.emit(actor, "missileLockReady", {})

func guided_target(index: int):
	if index < 0 or index >= lock_progress.size() or lock_progress[index] < 1: return null
	return lock_targets[index]

func cycle_secondary() -> void:
	var choices: Array = actor.model.secondary_slots
	if choices.is_empty(): return
	select_secondary(int(choices[(choices.find(actor.secondary_slot)+1)%choices.size()]))

func select_secondary(slot: int) -> void:
	if slot not in actor.model.secondary_slots: return
	var draw_time := float(weapon(slot).get("tuning", {}).get("switchTime", 0.1))
	if not native_kernel.select(slot, true, draw_time): return
	if wrist_active: interrupt_wrist()
	actor.secondary_slot = slot
	if _display[Display.PENDING] is Array:
		jobs = jobs.filter(func(job): return int(job.slot) == actor.slot or job.has("station"))
	elif has_pending():
		native_kernel.retain_main_rounds(actor.slot)
	lock_targets[slot] = null; lock_progress[slot] = 0.0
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
	if columns_changed: _bind_columns()
	return native_kernel.pickup(preview, resource_slot, supply_remainders)

func resupply(delta: float) -> void:
	if columns_changed: _bind_columns()
	native_kernel.supply(delta, AMMO_SUPPLY_INTERVAL, supply_remainders)

func activate_slot(index: int) -> void:
	if not simulated_slots.has(index):
		simulated_slots.append(index)
		native_kernel.clock_plan(simulated_slots)

# Keep column order in sync with snapshot_schema.ARSENAL_FIELDS.
func snapshot_columns() -> Array:
	var public_jobs:=[]
	if has_pending():
		for mask in native_kernel.snapshot_locks():
			public_jobs.append({"payload":{"locksActions":mask != 0}})
	# One direct pass avoids a callable per weapon per soldier. Do not retain
	# references to live targets in the snapshot sent to worker threads.
	var locks:Array=lock_targets.duplicate()
	for i in locks.size():
		var target=locks[i]
		locks[i]=target.actor_id if target!=null and is_instance_valid(target) else -1
	# Only duplicates escape. Avoid pinning private timers on every AI
	# just because a remote client needs a snapshot of this battle.
	var exposed := _exposed
	if exposed != ALL_COLUMNS: native_kernel.prepare_snapshot()
	_exposed = ALL_COLUMNS
	var snapshot := [weapon_ready.duplicate(),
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
	_exposed = exposed
	return snapshot
