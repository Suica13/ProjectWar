extends Node
const MAX_CONVERGENCE := deg_to_rad(10.0)
const Launcher = preload("res://scripts/core/launcher_rules.gd")
var actor: WarCombatActor
var native_kernel: RefCounted = preload("res://scripts/core/battle_backend.gd").required("WarWeaponController")
# Stable read view from WarWeaponController.Storage. The C# row owns all
# writes, including corrections, and updates the view at each changed field.
var _display: Array = native_kernel.presentation
enum Display { SWITCH_REMAINING, CHANNEL_REMAINING, CHARGE, SECONDARY_CHARGE, ARTILLERY_SLOT, AIMING_ARTILLERY, CHARGE_SLOT, SECONDARY_CHARGE_SLOT, COMBO, COMBO_SLOT, PRIMARY_HELD, SECONDARY_HELD, WRIST_ACTIVE, COMBO_BUFFERED, COUNTER_STANCE, PENDING, SPECIAL_STAGE, MELEE_PAYLOAD }
# The kernel owns these columns until a script obtains an Array reference.
# A retained alias may be edited at any later tick, even inside a signal.
enum Column { READY = 1, RELOAD = 2, HEAT = 4, LOCKED = 8, AMMO = 16, RESERVE = 32 }
const ALL_COLUMNS := 63
var _exposed := ALL_COLUMNS

# Temporary removal from the tree is legal when ownership changes. Release
# native array handles only when this controller is actually being deleted.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(native_kernel):
		native_kernel.release_views()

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
var battery_clock: float:
	get: return native_kernel.battery_clock
	set(value): native_kernel.battery_clock = value
# Immutable for the lifetime of a loadout. Dynamic ammo, timers and heat
# stay in the original arrays used by prediction, supply and the HUD.
class SlotPlan:
	# The firing kernel reuses a compiled schedule until a live edit.
	var launch_revision := 0
	var battery:
		set(value):
			battery = value
			launch_revision += 1
	var charge: float:
		set(value):
			charge = value
			launch_revision += 1
	var charge_stage: Dictionary
	var charged_release: Dictionary
	var primary_repeat: bool
	var secondary_repeat: bool
	var wrist: bool:
		set(value):
			wrist = value
			launch_revision += 1
	var bit_launcher: bool
	var has_heat: bool
	# Heat controls the lockout. Only weapons without a separate magazine
	# may spend a reserve round directly at the muzzle.
	var reserve_feed: bool
	var recovery: float
	var hot_recovery: float
	var reload_time: float
	var ranged: bool
	var shooting_speed: float
	var damage_rate: float
	var max_range: float
	var sniper: bool
	var reserve_limit: int
	var cooldown: float:
		set(value):
			cooldown = value
			launch_revision += 1
	var offsets := PackedFloat64Array():
		set(value):
			offsets = value
			launch_revision += 1
	var fixed_barrels := PackedInt32Array():
		set(value):
			fixed_barrels = value
			launch_revision += 1
	var artillery_start := 0.0:
		set(value):
			artillery_start = value
			launch_revision += 1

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
		shooting_speed = Launcher.shooting_speed(w)
		var damage := maxf(float(w.get("damage", 0)), float(w.get("explosionDamage", 0)))
		damage_rate = damage / maxf(0.2, float(tuning.get("interval", 1)))
		if w.has("irradiation") and not w.irradiation.get("short",false): damage_rate *= int(w.irradiation.ticks)
		max_range = float(w.get("mortar", tuning).get("range", 150))
		sniper = w.get("category", "") == "sniper" or str(w.get("template", "")).begins_with("sniper_")
		reload_time = 1.0 if w.get("parameters", {}).get("kind", "") == "head_vulcan" else maxf(0.1, float(tuning.get("reload", 2)))
		if w.has("turretTiming") and not w.turretTiming.get("offsets", []).is_empty() and not w.get("muzzle", {}).get("mounts", []).is_empty():
			offsets = PackedFloat64Array(w.turretTiming.offsets)
			battery = controller.compile_battery(w.muzzle.mounts, w.turretTiming.get("fixedMounts", false),
				offsets[offsets.size() - 1] + float(w.turretTiming.cooldown))
			cooldown = battery.interval()
			damage_rate = damage * offsets.size() / cooldown
			return
		if w.get("irradiation",{}).get("short",false):
			# All emitters belong to one action, even when the source gun has
			# a burst schedule. Don't spend more ammunition during the warning.
			cooldown = maxf(float(tuning.get("interval",0.0)),float(tuning.get("windup",0.0))+w.irradiation.warningSeconds+w.irradiation.duration)
			offsets.append(float(tuning.get("windup",0.0)) / shooting_speed)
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
			float(tuning.get("interval", 0.5)), schedule, mounts, w.has("mortar"), channel, shooting_speed)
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
var lock_targets: Array = []:
	set(value):
		lock_targets = value
		native_kernel.lock_targets = value
var lock_progress: Array = []:
	set(value):
		lock_progress = value
		native_kernel.lock_progress = value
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
var melee_payload: Dictionary:
	get: return _display[Display.MELEE_PAYLOAD]
	set(value): native_kernel.melee_payload = value
var serial: int:
	get: return native_kernel.serial
	set(value): native_kernel.serial = value
var special_stage: Dictionary:
	get: return _display[Display.SPECIAL_STAGE]
	set(value): native_kernel.special_stage = value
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

# Used only for stateless catalog queries by the editor and other static API
# consumers. Each live actor has its own native_kernel and state columns.
static var _catalog
static func _catalog_rules():
	if _catalog == null:
		_catalog = preload("res://scripts/core/battle_backend.gd").required("WarWeaponController")
	return _catalog

static func timed_melee_weapon(source: Dictionary, animations: Dictionary = {}, passive_speed := 1.0) -> Dictionary:
	return _catalog_rules().timed_melee_weapon(source, animations, MELEE_COOLDOWN, MELEE_RECOVERY_SCALE, B_WINDUP_LIMIT, passive_speed)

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
	const Tactics = preload("res://scripts/ai/combat.gd")
	native_kernel.ai_loadout(PackedInt32Array(actor.model.main_slots), Tactics.SNIPER_LEAD,
		Tactics.SNIPER_AIM_ERROR_DEGREES, Tactics.ORDINARY_AIM_ERROR_DEGREES)
	_free_jobs.clear()
	native_kernel.bind_triggers(active_weapons, _free_jobs, plans, barrels)
	simulated_slots.clear()
	for slot in actor.model.main_slots + actor.model.secondary_slots:
		if not simulated_slots.has(int(slot)): simulated_slots.append(int(slot))
	compile_timings({})
	for index in range(count):
		var plan := plans[index]
		weapon_ready.append(0.0); reloads.append(0.0); heats.append(0.0); locked.append(false); barrels.append(0)
		actor.ammo.append(0 if plan.reserve_feed else capacities[index]); reserves.append(plan.reserve_limit); empty_notified.append(false)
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
	native_kernel.lock_targets = lock_targets
	native_kernel.lock_progress = lock_progress
	clear_pending(); special_stage = {}; melee_payload = {}; channel_target = Vector2.ZERO

# Recompile from the original weapons when a system starts or ends. Keep all
# live ammo, heat, switch and reload clocks bound to the same slot arrays.
func compile_timings(system: Dictionary) -> void:
	var passive_speed := preload("res://scripts/core/unit_balance.gd").melee_speed_multiplier(actor.model.unit)
	passive_speed *= float(system.get("meleeSpeedMultiplier", 1.0))
	var shooting_multiplier := float(system.get("shootingSpeedMultiplier", 1.0))
	for index in range(active_weapons.size()):
		var w: Dictionary = actor.model.weapons[index]
		if w.get("combos", []).is_empty() and shooting_multiplier != 1.0:
			w = w.duplicate()
			w.shootingSpeed = Launcher.shooting_speed(w) * shooting_multiplier
		if not w.get("combos", []).is_empty():
			w = timed_melee_weapon(w, actor.model.animations, passive_speed)
		active_weapons[index] = w
		if beam_reserve_limit(w) > 0 and not w.get("heat") is Dictionary:
			var spec: Dictionary = w.get("parameters", {})
			w.heat = {"perShot":float(spec.get("heat",30)),"recovery":float(spec.get("recovery",7.5)),"overheatRecovery":float(spec.get("overheatedRecovery",10))}
		capacities[index] = magazine_capacity(w)
		lock_seconds[index] = float(w.get("lockSeconds", 0))
		var plan := SlotPlan.new(w, initial_reserve(w), native_kernel)
		if not plan.ranged:
			plan.cooldown = w.recovery
			if plan.charge > 0 and w.has("meleeCharge"):
				native_kernel.charge_stages(w, plan)
		plans[index] = plan
		native_kernel.define_slot(index, capacities[index], plan.reserve_limit, plan.reserve_feed,
			plan.has_heat, plan.reload_time, plan.ranged,
			plan.charge, plan.cooldown, plan.primary_repeat, plan.secondary_repeat, plan.wrist,
			plan.offsets.size() == 1 and plan.offsets[0] == 0.0, plan.recovery, plan.hot_recovery)
		native_kernel.define_handling(index, plan.secondary_repeat, w.has("irradiation"),
			lock_seconds[index] > 0, float(w.get("mortar", {}).get("channel", 3.0)),
			float(w.get("recovery", w.get("tuning", {}).get("interval", 0.75))), not plan.charge_stage.is_empty(),
			not plan.fixed_barrels.is_empty())
		native_kernel.define_order(index, _ordered_weapon(w), plan.ranged)
		_bind_ai_profile(index)
		if not plan.ranged:
			native_kernel.define_melee(index, w.combos, plan.charged_release, plan.charge_stage,
				float(w.get("meleeMotion", {}).get("lungeDuration", NAN)), float(w.get("boostLungeSpeedPercent", 75)), w.meleeSpeed)
		w["locksActions"] = bool(w.get("locksActions", w.has("mortar")))
		var immediate: bool = w.has("mortar") or w.get("type") == "welder"
		var ordinary: bool = plan.ranged and plan.battery == null and not immediate and not plan.wrist \
			and plan.charge <= 0 and lock_seconds[index] <= 0 and not w.has("delivery") \
			and not w.has("counter") and not w.has("irradiation") and not w.get("placeholder", false) \
			and w.get("id") != "none" and w.get("id") != TOOL_ID and float(w.get("stopToFireDuration",0)) <= 0 \
			and not preload("res://scripts/core/weapon_modules.gd").blocked(w,actor)
		var clip: String = w.clip if w.get("clip") is String else ""
		var duration: float = float(actor.model.get("animations",{}).get(clip,{}).get("duration",0.5)) if not clip.is_empty() else 0.5
		native_kernel.define_burst(index, plan.offsets, immediate, ordinary, clip, duration, Launcher.independent_landing(w), plan.shooting_speed)

const Modes = preload("res://scripts/core/cannon_modes.gd")

# Convert editor data once per equipment change. No dictionaries are sent to
# the simulation worker.
func _bind_ai_profile(index: int) -> void:
	var w := active_weapons[index]
	var spec := plans[index]
	var tuning: Dictionary = w.get("tuning", {})
	var mortar: Dictionary = w.get("mortar", {})
	var mount: Dictionary = w.get("muzzle", {})
	if mount.has("mounts") and not mount.mounts.is_empty(): mount = mount.mounts[0]
	var travel: float = 0.0 if spec.ranged else float(w.combos[0].get("additionalMovementBaseDistance",0)) * 26.0
	var lead := minf(1.0 / Launcher.MORTAR_SPEED_SCALE, Launcher.mortar_duration(mortar) * 0.35)
	var safety := float(w.get("explosionRadius",mortar.get("blastRadius",156))) + float(mortar.get("radius",0)) + WarCombatActor.RADIUS
	native_kernel.ai_mount(index, spec.damage_rate, spec.max_range, spec.sniper, float(tuning.get("speed",0)),
		Launcher.ground_only(w), float(tuning.get("range",150)) + travel + 80,
		Launcher.mortar_min(mortar) if w.has("mortar") else -1.0, lead,
		maxf(0.1, float(w.airBomb.get("gravity",50))) if w.has("airBomb") else 0.0,
		float(w.get("explosionRadius",120)), safety,
		float(tuning.get("range",300)) if w.get("counter",{}).get("active",false) else -1.0,
		float(tuning.get("switchTime",0.2)), float(w.get("lockSeconds",0)), str(mount.get("bone","")),
		Launcher.mode(w) == "auto")

func _outer_radius(weapon_data: Dictionary) -> float:
	return preload("res://scripts/core/weapon_distances.gd").outer(weapon_data)

func cycle_mode(index: int) -> bool:
	return native_kernel.cycle_mode(index, actor.model.weapons)

func weapon(index: int) -> Dictionary:
	return active_weapons[clampi(index, 0, active_weapons.size()-1)] if not active_weapons.is_empty() else actor.model.weapons[clampi(index, 0, actor.model.weapons.size()-1)]
func capacity(index: int) -> int:
	return capacities[clampi(index, 0, capacities.size() - 1)] if not capacities.is_empty() else magazine_capacity(weapon(index))
static func magazine_capacity(w: Dictionary) -> int:
	return _catalog_rules().magazine_capacity(w)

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
	return native_kernel.ordered_weapon(w)

func action_locked() -> bool:
	return native_kernel.blocked(not special_stage.is_empty() or not actor.clash.is_empty(), has_pending())

func shield_blocked(index: int) -> bool:
	return actor.shield_hp <= 0 and weapon(index).get("requiresIntactShield", false)

# Physical damage prevents use, not selection. All firing paths use this check,
# including shots queued before an arm or a shield was lost.
func damage_blocked(index: int) -> bool:
	return native_kernel.damage_blocked(index)

func interrupt_wrist() -> void:
	native_kernel.interrupt_wrist()

func cancel_broken_weapons() -> void:
	native_kernel.cancel_broken()

func switch_to(index: int) -> void:
	native_kernel.choose_slot(index, false)

func reload_weapon(index: int = -1) -> void:
	if index < 0: index = actor.slot
	native_kernel.reload_weapon(index)

func interrupt_artillery() -> void:
	native_kernel.interrupt_artillery()

# A symmetric wrist weapon owns the firing input through the last round.
# Dedicated alternating launchers keep their existing barrel schedule.
func wrist_busy() -> bool:
	return native_kernel.wrist_busy()

func step_timers(delta: float) -> void:
	native_kernel.tick_clocks(delta)

# Standalone, editor and training callers share the roster's native entry.
func step(delta: float) -> void:
	native_kernel.advance(delta)

func trigger(index: int, charged := false, previous := 0.0, delta := 0.0) -> bool:
	return native_kernel.trigger(index, charged, previous, delta)

# Scene queries and shared data adapters. Decisions, timeline, resource
# consumption, shot identity and ordered signal dispatch belong to C#.
func _module_allowed(index: int, w: Dictionary) -> bool:
	const Modules = preload("res://scripts/core/weapon_modules.gd")
	if Modules.blocked(w, actor): return false
	match Modules.kind(w):
		"bits":
			return Modules.valid_lock(actor, guided_target(index), w) and not actor.get_parent().projectile_system.modules.busy(actor, w.id)
		"sonar": return actor.over_water or actor.submerged
	return true

func _charged_payload(shot: Dictionary) -> Dictionary:
	return preload("res://scripts/core/developer_weapon_rules.gd").charged_weapon(shot)

func _independent_landing(shot: Dictionary) -> bool:
	return Launcher.independent_landing(shot)

func _lunge_limits(heat: float) -> PackedFloat64Array:
	return PackedFloat64Array([actor.abilities.boost_action_cost(heat), actor.motor.boost_capacity,
		float(actor.abilities.active.get("type", "") == "overboost")])

static func converged_bearing(center: Vector2, muzzle: Vector2, target: Vector2, bearing: float) -> float:
	return preload("res://scripts/core/battle_backend.gd").required("WarWeaponController").converged_bearing(center, muzzle, target, bearing)

func _lead_target(origin: Vector2, weapon: Dictionary) -> Vector2:
	var aim := actor.order_target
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
	return aim

func launch_bearing(origin: Vector2, weapon: Dictionary, barrel: int) -> float:
	return native_kernel.launch_bearing(origin, weapon, barrel)

func barrel_blocked(w: Dictionary, barrel: int) -> bool:
	return native_kernel.barrel_blocked(w, barrel)

func _emit(index: int, payload: Dictionary, station: int = -1, round_index: int = 0, paid := false) -> void:
	native_kernel.emit_round(index, payload, station, round_index, paid)

func _begin_melee(index: int, number: int, prepared := 0.0) -> void:
	native_kernel.begin_melee(index, number, prepared)

func _step_melee(delta: float) -> void:
	if columns_changed: _bind_columns()
	native_kernel.step_melee(delta, not special_stage.is_empty())

func begin_special(index: int, stage: Dictionary, _target, damage_multiplier: float, dp_multiplier: float) -> void:
	native_kernel.begin_special(index, stage, actor.model.main_slots,
		actor.model.unit.get("counterMode", "weapon_f") == "push", damage_multiplier, dp_multiplier)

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
	return native_kernel.current_stage()

func _update_lock(index: int, delta: float) -> void:
	native_kernel.update_lock(index, delta, lock_seconds[index])

# Keep live spatial queries on the scene thread. False is an editor without a
# battlefield, null is an in-game obstruction or a lost target.
func _find_lock(index: int) -> Variant:
	var world := actor.get_parent() as WarBattleWorld
	if world == null: return false
	if world.strategic != null and world.strategic.jammed(actor.position): return null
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
	return target

func guided_target(index: int):
	return native_kernel.guided_target(index)

func cycle_secondary() -> void:
	native_kernel.cycle_secondary(actor.model.secondary_slots)

func select_secondary(slot: int) -> void:
	if slot in actor.model.secondary_slots: native_kernel.choose_slot(slot, true)

func _legal_artillery_target(spec: Dictionary, target: Vector2) -> bool:
	if not target.is_finite() or target.x < 0 or target.y < 0 or target.x > Session.city.width or target.y > Session.city.height: return false
	return preload("res://scripts/core/launcher_rules.gd").mortar_in_range(spec, actor.position.distance_to(target))

func _artillery_rate() -> float:
	return actor.motor.turns[0] * (1.25 if actor.in_space else 1.0)

func request_artillery(index: int, target: Vector2) -> bool:
	return native_kernel.request_artillery(index, target, actor.model.main_slots, actor.model.secondary_slots)

static func beam_reserve_limit(w: Dictionary) -> int:
	return _catalog_rules().beam_reserve_limit(w)

static func initial_reserve(w: Dictionary) -> int:
	return _catalog_rules().initial_reserve(w)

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
