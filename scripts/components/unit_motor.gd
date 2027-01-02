extends Node
const MobilityUnits = preload("res://scripts/core/mobility_units.gd")
var actor: WarCombatActor
var native_kernel: RefCounted = preload("res://scripts/core/battle_backend.gd").required("WarMotorKernel")

# Cold configuration mirror for AI, HUD, input bindings and effects. Only the
# motor kernel computes the effective speeds, penalties and fuel parameters.
var unit: Dictionary = {}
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
var boost_recover := boost_capacity / 7.5
var boost_overheat_recover := boost_capacity / 5.0
var vehicle_type := ""
var airborne_vehicle := false
var vehicle_inertia := -1.0
var adaptability: Dictionary = {}:
	set(value):
		adaptability = value
		native_kernel.configure_terrain(value)
var forced_injection := false
var flight_boost_bonus := 0.0
var startup_bonus := 0.0
var boost_allowed := true

# Single live copy for restarts, driver handovers and network corrections.
var boost_initial_speed: float:
	get: return native_kernel.boost_initial_speed
	set(value): native_kernel.boost_initial_speed = value
var boost_impulse_pending: bool:
	get: return native_kernel.boost_impulse_pending
	set(value): native_kernel.boost_impulse_pending = value
var boost_held: bool:
	get: return native_kernel.boost_held
	set(value): native_kernel.boost_held = value
var boost_age: float:
	get: return native_kernel.boost_age
	set(value): native_kernel.boost_age = value
var boost_cooldown: float:
	get: return native_kernel.boost_cooldown
	set(value): native_kernel.boost_cooldown = value
var foot_clock: float:
	get: return native_kernel.foot_clock
	set(value): native_kernel.foot_clock = value

func configure(model: Dictionary) -> void:
	unit = model.unit
	bounds = Vector2(Session.city.width - 32, Session.city.height - 32)
	var mounted := not actor.sfs_unit.is_empty()
	var drive := actor.sfs_unit if mounted else unit
	vehicle = drive.get("vehicleController", {})
	vehicle_type = str(vehicle.get("type", ""))
	adaptability = drive.get("stats", {}).get("adaptability", {} if mounted else drive.get("sourceStats", {}).get("adaptability", {}))
	# Reuse the catalog's import/editor unit conversion on the cold path.
	var turn_delta := 0.0 if mounted else MobilityUnits.equipment_turn_delta(unit)
	native_kernel.configure_motor(self, model, actor.broken_parts,
		MobilityUnits.speed_scale(unit), MobilityUnits.equipment_speed_delta(unit),
		MobilityUnits.WORLD_SPEED_PER_SOURCE_UNIT / MobilityUnits.PANEL_POINTS_PER_SOURCE_UNIT,
		deg_to_rad(MobilityUnits.turn_degrees(drive,"move") + turn_delta),
		deg_to_rad(MobilityUnits.turn_degrees(drive,"boost") + turn_delta),
		mounted, MobilityUnits.speed(drive,"move") if mounted else 0.0,
		MobilityUnits.speed(drive,"boost") if mounted else 0.0)
	actor.parts.boost_pose = native_kernel.boost_pose

# Editor and isolated previews. Battle ticks invoke the same managed kernel
# directly and include these flags in the actor's existing pose submission.
func step(delta: float) -> void:
	if unit.is_empty(): configure(actor.model)
	native_kernel.step_motor(delta)

func _footsteps(delta: float, walking: bool) -> void:
	var contacts: int = native_kernel.advance_steps(delta, walking, actor.elevation)
	for i in contacts: actor.feedback.emit(actor, "footstep", {})

func brake(delta: float) -> void:
	native_kernel.brake_motor(delta)

func terrain_mobility() -> float:
	return native_kernel.terrain_mobility()

func startup_speed(cruise: float, age: float) -> float:
	return native_kernel.startup_speed(cruise, age)

func apply_start_impulse(direction: Vector2, cruise: float) -> void:
	if not boost_impulse_pending: return
	boost_impulse_pending = false
	actor.velocity = native_kernel.start_impulse(actor.velocity, direction, actor.facing, cruise,
		actor.in_space, actor.stun_remaining > 0, actor.boosting)
