extends Node
const MobilityUnits = preload("res://scripts/core/mobility_units.gd")
var actor: WarCombatActor
var native_kernel: RefCounted
var use_native := true
func _ready() -> void:
	native_kernel = preload("res://scripts/core/battle_backend.gd").create("WarMotorKernel", "--script-motor")

var unit: Dictionary = {}
var mobility: Dictionary = {}
var duel: Dictionary = {}
var vehicle: Dictionary = {}
var speeds := PackedFloat32Array()
var turns := PackedFloat32Array()
var bounds := Vector2.ZERO
var tank := false
var track_audio := false
var hover := false
var hover_skirt := 0.0
var boost_capacity := 100.0
var boost_start_use := 20.0
var boost_use := 10.0
var boost_recover := 25.0
var boost_overheat_recover := 35.0
var vehicle_type := ""
var airborne_vehicle := false
var vehicle_inertia := -1.0
var adaptability: Dictionary = {}
var _ground_gain := 1.0
var turrets: Array = []
var forced_injection := false
var foot_cycle := 0.95
var foot_contacts: Array = [0.25, 0.75]
func configure(model: Dictionary) -> void:
	unit = model.unit; mobility = unit.get("mobility", {}); duel = unit.get("duel", {}); vehicle = unit.get("vehicleController", {})
	boost_capacity = float(unit.get("boostCapacity", 100))
	boost_start_use = float(duel.get("boostFuelStartUse", 20))
	boost_use = float(duel.get("boostFuelUsePerSecond", 10))
	boost_recover = float(duel.get("boostRecoverSpeed", 25))
	boost_overheat_recover = float(duel.get("boostOverHeatRecoverSpeed", 35))
	vehicle_type = str(vehicle.get("type", ""))
	airborne_vehicle = vehicle_type == "aircraft" or (vehicle_type == "ship" and "Aircraft" in unit.get("unitTags", []))
	vehicle_inertia = float(vehicle.get("inertia", -1))
	turrets = vehicle.get("turrets", [])
	adaptability = unit.get("stats", {}).get("adaptability", unit.get("sourceStats", {}).get("adaptability", {}))
	forced_injection = unit.get("abilities", []).any(func(ability): return ability.id == "forced_injection")
	tank = unit.get("presentation", {}).get("movement", "") == "tank" or vehicle.get("type", "") == "tank" or str(unit.id).begins_with("RX_75") or unit.id in ["RMV_1", "RTX_440", "Type61"]
	boost_allowed = not tank or unit.id in ["RX_75", "RX_75R"]
	hover = unit.get("abilities", []).any(func(ability): return ability.id == "hover_movement")
	# Hybrid rigs can have MS or hover handling on a tracked chassis.
	track_audio = (tank and not hover) or unit.id in ["MS_06V", "YMT_05"]
	# The old effect sheet also encoded the footprint of the hover skirt.
	hover_skirt = 1.0 if hover else 0.0
	for layer in unit.get("layers", []):
		if str(layer.get("texture","")).get_file() == "HoverMove_1.png" and not layer.get("hidden", false):
			hover_skirt = clampf(float(layer.get("scale",0.35)) / 0.35,0.4,3.0)
			break
	foot_cycle = 0.6 if tank else float(model.animations.get("OnMovingWalk", {}).get("duration", 0.95))
	foot_contacts = [0.0] if tank else model.audio.get("footstep", {}).get("contacts", [0.25, 0.75])
	speeds.clear(); turns.clear(); bounds = Vector2(Session.city.width - 32, Session.city.height - 32)
	for prefix in ["move", "boost"]:
		turns.append(deg_to_rad(MobilityUnits.turn_degrees(unit, prefix) + MobilityUnits.equipment_turn_delta(unit)))
		for shielded in [false, true]:
			var base := float(mobility.get(prefix + "Speed", 1.0))
			var shield: Dictionary = mobility.get("shield", {})
			if shielded: base = base * float(shield.get("shield" + prefix.capitalize() + "SpeedPerBuff", 1)) + float(shield.get("shield" + prefix.capitalize() + "SpeedFixedBuff", 0))
			for bearing in ["Front", "Side", "Back"]:
				var speed := base * MobilityUnits.speed_scale(unit) * float(mobility.get(prefix + bearing + "SpeedModifier", 1))
				if prefix == "boost": speed = maxf(0, speed + MobilityUnits.equipment_speed_delta(unit))
				speeds.append(speed)
	startup_accel = maxf(0, float(mobility.get("boostStartForceAccelerationTime", 0)))
	startup_hold = maxf(0, float(mobility.get("boostStartForceHoldTime", 0)))
	startup_decel = maxf(0, float(mobility.get("boostStartForceDecelerationTime", 0)))
	startup_bonus = (75.0 if forced_injection else 50.0) * MobilityUnits.WORLD_SPEED_PER_SOURCE_UNIT / MobilityUnits.PANEL_POINTS_PER_SOURCE_UNIT
	startup_from_rest = bool(mobility.get("boostStartForceFromRest", false))
	var legs := int(actor.broken_parts.has("leftLeg")) + int(actor.broken_parts.has("rightLeg"))
	var arms := int(actor.broken_parts.has("leftArm")) + int(actor.broken_parts.has("rightArm"))
	actor.parts.boost_pose = boost_allowed and legs > 0
	var walk_factor := 1.0 - legs * 0.10
	var turn_factor := walk_factor - arms * 0.05
	for i in turns.size(): turns[i] *= turn_factor
	var thrust_factor := 0.75 if actor.broken_parts.has("backpack") else 1.0
	for i in speeds.size(): speeds[i] *= walk_factor if i < 6 else thrust_factor
	boost_recover *= thrust_factor
	boost_overheat_recover *= thrust_factor
	startup_bonus *= thrust_factor
	flight_boost_bonus = 50.0 * MobilityUnits.WORLD_SPEED_PER_SOURCE_UNIT / MobilityUnits.PANEL_POINTS_PER_SOURCE_UNIT * thrust_factor
	if not actor.sfs_unit.is_empty():
		# Both motor backends and input adapters use vehicle to choose steering.
		var carrier := actor.sfs_unit
		vehicle = carrier.vehicleController
		vehicle_type = vehicle.type
		turrets = vehicle.get("turrets",[])
		airborne_vehicle = true
		vehicle_inertia = float(vehicle.get("inertia",0.25))
		hover = false
		adaptability = carrier.stats.get("adaptability",{})
		for i in 2:
			var mode := "move" if i == 0 else "boost"
			turns[i] = deg_to_rad(MobilityUnits.turn_degrees(carrier,mode))
			var speed := MobilityUnits.speed(carrier,mode)
			for j in 6: speeds[i*6+j] = speed
	# SFS mounts and reconfiguration can replace the entire mobility table.
	_ground_gain = maxf(0.0, float(adaptability.get("ground",100))) * 0.01
	if native_kernel != null: native_kernel.configure_motor(self)
var boost_initial_speed := 0.0
var startup_accel := 0.0
var startup_hold := 0.0
var startup_decel := 0.0
var flight_boost_bonus := 50.0 * MobilityUnits.WORLD_SPEED_PER_SOURCE_UNIT / MobilityUnits.PANEL_POINTS_PER_SOURCE_UNIT
var startup_bonus := 0.0
var startup_from_rest := false
var boost_impulse_pending := false
var boost_allowed := true
var boost_held := false
var boost_age := 0.0
var boost_cooldown := 0.0
var foot_clock := 0.0

# Bit positions match WarMotorKernel.Input. The actor gathers these so the
# solver needs no per-flag GodotObject.Get calls back into the scene.
enum InputFlag {
	BOOSTING = 1 << 0,
	EXHAUSTED = 1 << 1,
	PRESSED = 1 << 2,
	HELD = 1 << 3,
	SPACE = 1 << 4,
	FLYING = 1 << 5,
	STUNNED = 1 << 6,
	SYSTEM = 1 << 7,
	BURNING = 1 << 8,
	CHANNELING = 1 << 9,
	SPECIAL = 1 << 10,
	CLASH = 1 << 11,
	TACKLING = 1 << 12,
	ALLOWED = 1 << 13,
	GUARD = 1 << 14,
	MELEE = 1 << 15,
	SHIELD = 1 << 16,
	SCOPED = 1 << 17,
	TRANSFORMED = 1 << 18,
	PENDING = 1 << 19,
	EVADING = 1 << 20,
	DRIVE_AXES = 1 << 21,
}

# Kept in sync with WarMotorKernel.Output. Audio stays on the scene thread.
enum Output { BOOST = 1, EXHAUSTED = 2, GUARD = 4, MOVING = 8, WALKING = 16 }
# With no pending ignition, heat, recoil, or boost, these states cannot
# change resources. They still run the complete steering and collision solver.
const CRUISE_INPUTS := InputFlag.ALLOWED | InputFlag.SHIELD | InputFlag.SPACE | InputFlag.SCOPED | InputFlag.GUARD | InputFlag.DRIVE_AXES | InputFlag.STUNNED | InputFlag.FLYING | InputFlag.BURNING | InputFlag.HELD
var cruise_enabled := true

func step(delta: float) -> void:
	if actor.order_boost and not boost_held: boost_initial_speed = 0.0 if startup_from_rest else actor.velocity.length()
	if native_kernel == null or not use_native:
		step_script(delta)
		return
	if unit.is_empty(): configure(actor.model)
	var flags := actor.motor_input_flags()
	var weapons := actor.arsenal
	var heading := weapons.stream_heading
	var aim := Vector2.from_angle(heading) if is_finite(heading) else actor.order_aim
	if flags & InputFlag.MELEE and weapons.native_kernel != null and weapons.special_stage.is_empty():
		native_kernel.prepare_strike(weapons.native_kernel, weapons.combo_slot, weapons.combo, weapons.combo_age, weapons.melee_payload.get("boost_lunge", false))
	# Almost every walker on a flat map uses the same terrain multiplier.
	# Keep the authoritative medium lookup for water, hills, space and flight.
	var terrain := _ground_gain
	if flags & (InputFlag.SPACE | InputFlag.FLYING) or airborne_vehicle or actor.submerged or actor.terrain_kind != "ground":
		terrain = terrain_mobility()
	var state: int
	var heat := actor.boost_heat
	var recoil := actor.knockback
	if cruise_enabled and not (flags & ~CRUISE_INPUTS) and heat == 0.0 and boost_cooldown == 0.0 and recoil == Vector2.ZERO:
		state = native_kernel.cruise(delta, actor.order_move, aim, actor.facing, terrain, flags)
		boost_age += delta
	else:
		var result: PackedFloat64Array = native_kernel.step_motor(delta, actor.order_move, aim, actor.facing,
			heat, boost_cooldown, boost_age, terrain, recoil, flags)
		state = int(result[0])
		heat = result[1]
		boost_age = result[2]
		boost_cooldown = result[3]
	boost_held = actor.order_boost
	actor.apply_motor_output(state, heat)
	if state & Output.WALKING:
		_footsteps(delta, true)
	else:
		foot_clock = 0.0

func _motor_ignition(heat: float) -> void:
	actor.boosting = true
	boost_age = 0
	boost_impulse_pending = true
	actor.boost_heat = heat
	actor.feedback.emit(actor, "boostStart", {})

func _check_roof() -> void:
	actor.get_parent().city.update_roof_exit(actor)

func step_script(delta: float) -> void:
	if unit.is_empty(): configure(actor.model)
	var capacity := boost_capacity
	var previous: bool = actor.boosting
	var tackling: bool = actor.tackle_remaining > 0
	var system := actor.abilities.active
	var unlimited: bool = system.get("type", "") == "overboost" and not system.has("selfDestruct")
	var evading := actor.abilities.evasion > 0
	boost_cooldown = maxf(0, boost_cooldown - delta)
	if actor.order_boost and not boost_held and not evading and (not actor.boost_exhausted or unlimited) and boost_cooldown == 0 and capacity > 0 and boost_allowed and actor.stun_remaining <= 0 and not actor.arsenal.action_locked():
		actor.boosting = true
		boost_age = 0
		boost_impulse_pending = true
		actor.boost_heat = minf(capacity, actor.boost_heat + actor.abilities.boost_action_cost(boost_start_use))
		actor.feedback.emit(actor, "boostStart", {})
	boost_held = actor.order_boost
	if not actor.order_boost or evading or actor.stun_remaining > 0 or actor.arsenal.action_locked():
		actor.boosting = false
		if previous: boost_cooldown = 0.1
	boost_age += delta
	var rate := boost_use if actor.boosting else -(boost_overheat_recover if actor.boost_exhausted else boost_recover)
	if rate > 0 and actor.in_space: rate *= 0.75
	if not system.is_empty():
		rate *= float(system.get("boostConsumptionMultiplier" if rate > 0 else "boostRecoveryMultiplier", 1))
	if actor.abilities.flying and not actor.in_space and not actor.boosting: rate = 0
	if tackling or evading: rate = 0
	if actor.burn_remaining > 0 and rate > 0: rate *= 1.25
	actor.boost_heat = clampf(actor.boost_heat + rate * delta, 0, capacity)
	if capacity > 0 and actor.boost_heat >= capacity and not unlimited:
		actor.boost_exhausted = true
		actor.boosting = false
		boost_cooldown = 0.1
	if actor.boost_heat == 0 or unlimited: actor.boost_exhausted = false
	if not boost_allowed and not tackling and not actor.boost_exhausted: actor.boost_heat = 0; actor.boosting = false
	if tackling: actor.boosting = true
	actor.guarding = actor.order_guard and actor.stun_remaining <= 0 and not actor.arsenal.attacking()
	var turn := turns[1 if actor.boosting else 0] * (1.25 if actor.in_space else 1.0)
	var drive := actor.drive_axes and not tackling and not vehicle.is_empty()
	var direction: Vector2 = actor.order_move.limit_length()
	if actor.boosting and direction.is_zero_approx(): direction = Vector2.from_angle(actor.facing)
	if tackling: direction = Vector2.from_angle(actor.tackle_direction); actor.facing = actor.tackle_direction
	var channeling := actor.arsenal.channeling()
	if channeling:
		direction = Vector2.ZERO; actor.boosting = false; actor.guarding = false; actor.facing = actor.position.angle_to_point(actor.arsenal.channel_target)
	var aim: float = actor.order_aim.angle() if actor.order_aim.length_squared() > 0.001 and actor.arsenal.special_stage.is_empty() else actor.facing
	if is_finite(actor.arsenal.stream_heading): aim = actor.arsenal.stream_heading
	if not vehicle.is_empty():
		if drive:
			direction = Vector2.ZERO
			if not channeling and actor.stun_remaining <= 0:
				actor.facing = wrapf(actor.facing + actor.order_move.x * turn * delta, -PI, PI)
				direction = Vector2.from_angle(actor.facing) * -actor.order_move.y
		elif direction.length_squared() > 0.001: actor.facing = rotate_toward(actor.facing, direction.angle(), turn * delta)
		for turret in turrets:
			var idle := deg_to_rad(float(turret.get("idleDir", 0)))
			var arc := deg_to_rad(float(turret.get("arc", 180)))
			var target := idle + clampf(wrapf(aim - actor.facing - idle, -PI, PI), -arc, arc)
			actor.turret_angles[turret.bone] = rotate_toward(float(actor.turret_angles.get(turret.bone, idle)), target, PI * delta)
	else:
		actor.facing = rotate_toward(actor.facing, aim, turn * delta * (0.5 if actor.arsenal.melee_active() else 1.0))
	var relative := wrapf(direction.angle() - actor.facing, -PI, PI)
	var bearing := 0 if absf(relative) < PI / 4 else (2 if absf(relative) > PI * 0.75 else 1)
	var speed := float(speeds[(6 if actor.boosting else 0) + (3 if actor.shield_hp > 0 else 0) + bearing])
	if actor.boosting and actor.abilities.flying and not actor.in_space: speed += flight_boost_bonus
	if actor.order_scoped: speed *= 0.75
	if actor.guarding and not actor.boosting: speed *= 0.65
	if tackling: speed *= 1.5
	speed *= terrain_mobility() * actor.abilities.speed_multiplier() * (1.25 if actor.in_space else 1.0)
	if actor.abilities.transformed and not actor.config.get("flight_weapons",false) and actor.abilities.find_type(["transform"]).get("deploymentMode", false): speed = 0
	var target_velocity := direction * speed
	if not drive and not vehicle.is_empty(): target_velocity = Vector2.from_angle(actor.facing) * direction.length() * speed
	var lunge := 1.0
	if actor.arsenal.melee_active():
		lunge = actor.arsenal.boost_lunge_multiplier()
		target_velocity = (target_velocity + actor.arsenal.lunge_velocity()) * lunge
	if actor.stun_remaining > 0: target_velocity = Vector2.ZERO; direction = Vector2.ZERO
	var driving: bool = direction.length_squared() > 0.001 or actor.boosting
	var tau := vehicle_inertia if vehicle_inertia >= 0 else ((0.48 if driving else 0.64) if hover and not actor.in_space else (0.24 if driving else 0.32))
	if tackling: tau = 0.025
	if vehicle_type == "aircraft": tau *= 1.5
	elif actor.abilities.flying and not actor.in_space and vehicle_type != "ship": tau *= 1.25
	if actor.in_space: tau *= 2.0 * (1.25 if vehicle_type == "aircraft" else (1.1 if vehicle_type == "ship" else 1.0))
	actor.velocity = target_velocity if lunge > 1.0 and direction.length_squared() > 0.001 and actor.stun_remaining <= 0 else actor.velocity.lerp(target_velocity, 1 - exp(-delta / maxf(0.025, tau)))
	if boost_impulse_pending: apply_start_impulse(direction, speed)
	if channeling: actor.velocity = actor.velocity.move_toward(Vector2.ZERO, 525 * delta)
	if not driving and actor.velocity.length() < 0.5: actor.velocity = Vector2.ZERO
	if actor.abilities.evasion > 0: actor.velocity = evasion_velocity()
	if actor.knockback.length_squared() > 1:
		actor.velocity = actor.knockback; actor.knockback = actor.knockback.move_toward(Vector2.ZERO, 525 * delta)
	if actor.has_meta("roof_exit"): actor.get_parent().city.update_roof_exit(actor)
	actor.move_and_slide()
	var position := actor.position
	var clamped := position.clamp(Vector2(32, 32), bounds)
	if clamped != position: actor.position = clamped
	actor.visual.rotation = actor.body_facing()
	actor.visual.boosting = actor.boosting
	actor.visual.guarding = actor.guarding or actor.arsenal.counter_stance
	actor.visual.moving = actor.stun_remaining <= 0 and driving and actor.velocity.length_squared() > 25
	_footsteps(delta, actor.visual.moving and not actor.in_space and not tank and not actor.boosting and not hover and vehicle_type not in ["aircraft", "ship"])

func _footsteps(delta: float, walking: bool) -> void:
	if walking and not track_audio and not actor.parts.boost_pose and actor.elevation <= 1.1 and not actor.on_foot():
		var previous_step := foot_clock; foot_clock += delta
		for contact in foot_contacts:
			if floori((foot_clock - float(contact)) / foot_cycle) > floori((previous_step - float(contact)) / foot_cycle): actor.feedback.emit(actor, "footstep", {})
	else:
		foot_clock = 0

func brake(delta: float) -> void:
	if actor.velocity.is_zero_approx():actor.velocity=Vector2.ZERO;return
	actor.velocity = actor.velocity.move_toward(Vector2.ZERO, (262.5 if actor.in_space else 525.0) * delta)
	actor.move_and_slide()

func terrain_mobility() -> float:
	var key := actor.UnitEnvironment.mobility_medium(actor)
	if key == "ground":
		key = actor.terrain_kind
	return maxf(0, float(adaptability.get(key, 100))) * 0.01

# A roll pays once and uses equipped thrust independently of ordinary boosting.
func evasion_velocity() -> Vector2:
	var direction: Vector2 = actor.abilities.evade_direction
	var angle := absf(angle_difference(actor.facing, direction.angle()))
	var bearing := 0 if angle < PI * 0.25 else (2 if angle > PI * 0.75 else 1)
	var thrust := float(speeds[(9 if actor.shield_hp > 0 else 6) + bearing])
	if actor.abilities.flying and not actor.in_space: thrust += flight_boost_bonus
	return direction * thrust * terrain_mobility() * actor.abilities.speed_multiplier() * (1.25 if actor.in_space else 1.0)

func startup_active(age: float) -> bool:
	return startup_accel > 0 and startup_bonus > 0 and age < startup_accel + startup_hold + startup_decel

func startup_speed(cruise: float, age: float) -> float:
	if not startup_active(age): return cruise
	var peak := cruise + startup_bonus
	if age < startup_accel: return lerpf(boost_initial_speed, peak, age / startup_accel)
	if age < startup_accel + startup_hold: return peak
	return lerpf(peak, cruise, (age-startup_accel-startup_hold)/maxf(0.001,startup_decel))

func apply_start_impulse(direction: Vector2, cruise: float) -> void:
	if not boost_impulse_pending:return
	boost_impulse_pending=false
	# Ground hover propulsion must accelerate through its inertia. An instantaneous
	# launch impulse bypasses that inertia and makes heavy hover units jump to peak.
	if actor.stun_remaining>0 or not actor.boosting or (hover and not actor.in_space):return
	var heading:=direction.normalized() if not direction.is_zero_approx() else Vector2.from_angle(actor.facing)
	actor.velocity+=heading*maxf(0,cruise + startup_bonus - actor.velocity.dot(heading))
