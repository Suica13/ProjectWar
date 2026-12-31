class_name WarCombatActor
extends CharacterBody2D
signal fired(actor, origin, direction, weapon_data)
signal destroyed(actor, attacker)
signal feedback(actor, event, details)
const Visual = preload("res://scripts/gm_visual.gd")
const Motor = preload("res://scripts/components/unit_motor.gd")
const Arsenal = preload("res://scripts/components/weapon_controller.gd")
const Health = preload("res://scripts/components/unit_health.gd")
const Abilities = preload("res://scripts/components/unit_abilities.gd")
const Entry = preload("res://scripts/components/unit_entry.gd")
const BAR_WIDTH := 112.0
const BAR_HEIGHT := 12.0
var bar_top := -80.0
static var plate_font: FontVariation
const BAR_LEFT := -BAR_WIDTH / 2.0
const BADGE_SIZE := BAR_HEIGHT + 2.0
const PLATE_EDGE := Color("08131c")
const PLATE_TRACK := Color("20313e")
var plate: Node2D
var caption_layer: Node2D
var _caption_key := ""
var _caption_team := -1
var _caption_top := INF
var role_badge: Control
var viewer_locked := false
# Viewer-local result. Keep it out of combat and replicated state.
var fog_hidden := false
var fog_visibility := 1.0

# Targeting and plates lose contact immediately. Only the artwork crossfades.
func set_fog(hidden: bool, delta: float, instant: bool) -> void:
	var goal := 0.0 if hidden else 1.0
	if hidden != fog_hidden:
		fog_hidden = hidden
		plate_tick = -1
		if hidden and plate != null: plate.hide()
	if fog_visibility == goal: return
	fog_visibility = goal if instant else move_toward(fog_visibility,goal,delta / (0.15 if hidden else 0.23))
	modulate.a = smoothstep(0.0,1.0,fog_visibility)

# Optional durability fractions, negative when the unit lacks this defense.
var field_fraction := -1.0
var armor_fraction := -1.0
var entry_remaining := 0.0
var awaiting_deployment := false
var parked_by := -1
const EXIT_WALK_TIME := 0.5
var exit_remaining := 0.0
var exit_target := Vector2.ZERO

func update_exit_visual() -> void:
	# Keep the pilot above the parked sprite without adding a vertical bob.
	var walking := exit_remaining > 0.0
	visual.z_index = 200 if walking else 0
	visual.position.y = -elevation
	visual.moving = walking

var hit_radius_squared := 1600.0

func on_foot() -> bool:
	return config.get("unit") == "Pilot"

# The recall channel already replicates the timer, pose and destination.
# A repair token is issued only by the battle authority, never a client.
const REPAIR_PREFIX := "repair:"
var emergency_return_remaining := -1.0
var emergency_return_facing := 0.0
var emergency_return_destination := ""
var emergency_return_ready := false
var initial_position := Vector2.ZERO
func set_deployment_pending(pending: bool) -> void:
	awaiting_deployment = pending
	if pending and not is_player and get_parent() is WarBattleWorld:
		set_fog(get_parent().fog_of_war != null,0.0,true)
	presentation_active = not pending and not fog_hidden
	visible = presentation_active
	set_deferred("collision_layer", 0 if pending or exploded else 2)
	set_deferred("collision_mask", 0 if pending or exploded else (1 if in_space else 3))
	if pending:
		initial_position = position
		position = Vector2(-10000, -10000)
	else:
		reset_physics_interpolation()

func can_emergency_return() -> bool:
	if not sfs_unit.is_empty(): return false
	if abilities.flying or (not abilities.flight_spec.is_empty() and UnitEnvironment.airborne(self)): return false
	return not (on_foot() or parked_by >= 0 or emergency_return_remaining >= 0 or hp <= 0 or awaiting_deployment or entry_remaining > 0 or stun_remaining > 0 or not clash.is_empty() or tackle_remaining > 0 or arsenal.attacking() or arsenal.action_locked())

func repairing_at_depot() -> bool:
	return emergency_return_remaining >= 0 and emergency_return_destination.begins_with(REPAIR_PREFIX)

func begin_emergency_return(destination := "") -> bool:
	if destination.is_empty() or not can_emergency_return(): return false
	emergency_return_destination = destination
	emergency_return_remaining = 10.0
	emergency_return_facing = facing
	if model.animations.has("QuitPilot"): visual.play_attack(Visual.CROUCH if repairing_at_depot() else "QuitPilot")
	if repairing_at_depot():
		velocity = Vector2.ZERO
		order_guard = false; order_tackle = false; order_scoped = false
		order_system = false; order_flight = false; order_transform = false
	order_move = Vector2.ZERO; order_fire = false; order_secondary = false; order_boost = false
	return true

func cancel_emergency_return() -> void:
	if emergency_return_remaining < 0: return
	emergency_return_destination = ""
	emergency_return_ready = false
	emergency_return_remaining = -1.0
	if visual.attack_clip in ["QuitPilot",Visual.CROUCH]: visual.attack_clip = ""; visual.pose_valid = false

const UnitEnvironment = preload("res://scripts/components/unit_environment.gd")
var terrain_cell := Vector2i(-2147483648, -2147483648)
var terrain_kind := "ground"
var terrain_sample_position := Vector2.INF
var terrain_sample_bounds := Rect2()
var environment_visual_height := NAN
var terrain_water := false
var variable_terrain := true
var vertical_speed := 0.0
var submerged := false
var over_water := false
var in_space := false
var silhouette := false
var water_shader_depth := 0
var supplying := false
var landing_peak := 1.0
const Relief = preload("res://scripts/maps/battle_relief.gd")
var relief: Relief
var cliff_fall := false
var cliff_altitude := 0.0 # Absolute height during a fall, independent of sprite clearance.
var elevation := 1.0
var cargo = null
const RADIUS := 30.0
const PILOT_RADIUS := 11.0
var team := 0
var owner_peer:=0
var network_name:=""
var is_player := false
var config: Dictionary
var model: Dictionary
var attributes: Dictionary
var hp := 0.0
# Reserved for protocol 5 snapshot compatibility; EN is no longer a unit stat.
var energy := 0.0
var shield_hp := 0.0
var facing := 0.0
var slot := 1
var secondary_slot := -1
var tool_motion := -1.0
var weapon_ids: Array = []
var ammo: Array = []:
	set(value):
		ammo = value
		if arsenal != null: arsenal.columns_changed = true
var heat := 0.0
var overheated := false
var boost_heat := 0.0
var boost_exhausted := false
var cooldown := 0.0
var reload_remaining := 0.0
var reload_slot := -1
var respawn_remaining := 0.0
var death_age := 0.0
var exploded := false
var burst_left := 0
var visual: Visual
var motor: Motor
# The rider keeps its own weapons, pilot and sortie. Only locomotion is borrowed.
var sfs_unit: Dictionary = {}
const SFS_YAW := PI / 12.0

# Facing drives the aircraft. The rider aims relative to it, using the same
# aim vector already replicated for the owner, host and observers.
func body_facing() -> float:
	if sfs_unit.is_empty() or order_aim.length_squared() < 0.001: return facing
	return facing + clampf(angle_difference(facing,order_aim.angle()),-SFS_YAW,SFS_YAW)

var arsenal: Arsenal
var health: Health
var state_kernel: RefCounted = preload("res://scripts/core/battle_backend.gd").create("WarUnitState", "--script-unit-state")
var abilities: Abilities
var defeat_weapon: Dictionary = {}
var order_system := false
var order_boost_system := false
var order_flight := false
var order_transform := false
var clash: Dictionary = {}
var clash_ready := 0.0
var tackle_remaining := 0.0
var tackle_cooldown := 0.0
var tackle_direction := 0.0
var tackle_hits: Dictionary = {}
var order_tackle := false
var knockback := Vector2.ZERO
var guarding := false
var boosting := false
var dp := 0.0
var stun_remaining := 0.0
var burn_remaining := 0.0
var broken_parts: Dictionary = {}
var parts := preload("res://scripts/components/unit_parts.gd").new()
var turret_angles: Dictionary = {}
var order_move := Vector2.ZERO
var drive_axes := false
var order_aim := Vector2.RIGHT
var order_target := Vector2.ZERO
var aim_altitude := INF # Free aim samples the cursor tile when firing.
var order_zoom := 0.5
var order_scoped := false
var order_fire := false
var order_secondary := false
var order_boost := false
var order_guard := false
var path := PackedVector2Array()
var path_refresh := 0.0
var flash := 0.0
var invulnerable := 0.0
var presentation_active := true:
	set(value):
		if presentation_active == value: return
		presentation_active = value
		# The battle world still ticks simulation. Only per-render-frame presentation sleeps.
		set_process(value)
		if is_instance_valid(visual): visual.set_process(value)
		if value:
			plate_tick = -1
			if is_instance_valid(visual): visual.last_pose_window = -1
			queue_redraw()
var actor_id := 0
var spawn_index := 0
var render_accumulator := 0.0
var sim_time := 0.0
var fire_held: bool:
	get: return arsenal.primary_held if arsenal != null else false

func _ready() -> void:
	if get_parent() is WarBattleWorld: relief = get_parent().city.relief
	# Top-down contacts must block movement without inheriting another unit's velocity.
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	platform_floor_layers = 0
	platform_wall_layers = 0
	collision_layer = 2
	collision_mask = 3
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = RADIUS
	shape.shape = circle
	shape.name = "BodyCollision"
	add_child(shape)
	visual = Visual.new()
	visual.name = "Presentation"
	visual.actor = self
	visual.model = Session.model(config)
	add_child(visual)
	motor = Motor.new(); motor.name = "Motor"; motor.actor = self; add_child(motor)
	arsenal = Arsenal.new(); arsenal.name = "Arsenal"; arsenal.actor = self; add_child(arsenal)
	health = Health.new(); health.name = "Durability"; health.actor = self; add_child(health)
	abilities = load("res://scripts/components/unit_abilities.gd").new(); abilities.name = "Abilities"; abilities.actor = self; add_child(abilities)
	plate = Node2D.new()
	plate.name = "Nameplate"
	plate.material = preload("res://shaders/unlit_canvas.tres")
	plate.z_index = 512
	plate.draw.connect(_draw_plate)
	plate.hide()
	add_child(plate)
	# Keep the static glyph runs when only a meter changes. Draw names in a
	# separate z band so the renderer can batch the meter rectangles together.
	caption_layer = Node2D.new()
	caption_layer.name = "Callsign"
	caption_layer.use_parent_material = true
	caption_layer.z_index = 1
	caption_layer.draw.connect(_draw_caption)
	plate.add_child(caption_layer)
	role_badge = preload("res://scripts/ui/role_badge.gd").new()
	if plate_font == null:
		plate_font = FontVariation.new()
		plate_font.base_font = ThemeDB.fallback_font
		plate_font.variation_embolden = 0.65
	role_badge.custom_minimum_size = Vector2.ONE * BADGE_SIZE
	role_badge.size = role_badge.custom_minimum_size
	role_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	role_badge.hide()
	role_badge.use_parent_material = true
	role_badge.z_index = 2
	plate.add_child(role_badge)
	configure(config)

var form_weapon_state:Dictionary={}
func configure(loadout: Dictionary, draft: Dictionary = {}) -> void:
	tool_motion = -1.0
	form_weapon_state.clear();set_meta("authored_system_form",false)
	terrain_cell = Vector2i(-2147483648, -2147483648)
	terrain_sample_position = Vector2.INF
	terrain_sample_bounds = Rect2()
	# Skip terrain sampling on maps without water, mountains or forest.
	# A room has a fixed terrain definition until its next configuration.
	var terrain: Dictionary = Session.city
	variable_terrain = terrain.has("waterTileMask") or terrain.has("forestTileMask") or terrain.has("mountainTileMask") or not terrain.get("waterRegions", []).is_empty()
	terrain_kind = "ground"
	terrain_water = false
	config = loadout.duplicate(true)
	model = draft.duplicate(true) if not draft.is_empty() and OS.has_feature("editor") and Session.room.get("training",false) else Session.model(config)
	attributes = Session.model_stats(model,config)
	bar_top = -34.0 if on_foot() else -80.0
	role_badge.position = Vector2(BAR_LEFT - BADGE_SIZE - 2, bar_top + (BAR_HEIGHT - BADGE_SIZE) / 2.0)
	plate.queue_redraw()
	_configure_hull()
	motor.configure(model)
	weapon_ids = model.weapons.map(func(item): return item.id)
	slot = _spawn_weapon_slot()
	secondary_slot = int(model.secondary_slots[0]) if not model.secondary_slots.is_empty() else -1
	arsenal.reset(); abilities.reset()
	visual.model = model
	visual.weapon_slot = slot
	visual.build_model()
	restore(false)
	reset_physics_interpolation()

func _configure_hull() -> void:
	var rig_factor := Visual.ShipScale.rig_factor(model.unit)
	$BodyCollision.shape.radius = PILOT_RADIUS if on_foot() else RADIUS * rig_factor
	hit_radius_squared = 14.0 * 14.0 if on_foot() else 40.0 * 40.0 * rig_factor * rig_factor
	if role_badge != null: role_badge.role = preload("res://scripts/ui/unit_statistics.gd").menu_data().units.get(model.unit.id, {}).get("role", "general")
	var vehicle: Dictionary = model.unit.get("vehicleController", {})
	set_deferred("collision_mask", 2 if vehicle.get("type", "") in ["aircraft", "ship"] else 3)

func weapon_data(index: int = -1) -> Dictionary:
	return arsenal.weapon(slot if index < 0 else index)
func capacity(index: int) -> int:
	return arsenal.capacity(index)

func _spawn_weapon_slot() -> int:
	if model.unit.id == "Pilot": return 0
	# The numbers on the HUD index main_slots, not the weapon library.
	var mains: Array = model.main_slots
	for i in range(mini(2, mains.size()) - 1, -1, -1):
		var index := int(mains[i])
		if index < 0 or index >= model.weapons.size(): continue
		var weapon: Dictionary = model.weapons[index]
		if weapon.get("id", "none") in ["none", ""] or weapon.get("placeholder", false): continue
		if not weapon.get("disabled", false) and not weapon.get("binding_unavailable", false):
			return index
	return 0

func restore(new_sortie := true) -> void:
	# A new training life starts in the original hull. Reboarding and snapshot
	# configuration pass the live hull explicitly and must never re-arm it.
	if new_sortie and config.get("authored_form","") in ["armor_purge","ejection"]:
		var fresh := config.duplicate(true)
		fresh.erase("authored_form")
		configure(fresh)
		return
	if not sfs_unit.is_empty():
		sfs_unit = {}
		motor.configure(model)
	exit_remaining = 0.0
	set_defense_bars(-1.0, -1.0)
	health.reset_field()
	visual.z_index = 0
	form_weapon_state.clear()
	defeat_weapon.clear()
	emergency_return_destination = ""
	emergency_return_remaining = -1.0; emergency_return_ready = false
	emergency_return_destination = ""
	environment_visual_height = NAN
	velocity = Vector2.ZERO
	drive_axes = false
	order_move = Vector2.ZERO; order_aim = Vector2.from_angle(facing); order_target = position
	aim_altitude = INF
	order_fire = false; order_secondary = false; order_boost = false; order_guard = false; order_tackle = false
	order_system = false; order_boost_system = false; order_flight = false; order_transform = false; order_scoped = false
	boosting = false; guarding = false
	path = PackedVector2Array(); path_refresh = 0
	supplying = false
	cliff_fall = false
	vertical_speed = 0; submerged = false; over_water = false; silhouette = false; in_space = Session.city.get("environment", "") == "space"
	elevation = float(model.unit.get("vehicleController", {}).get("flightHeight", 1)); entry_remaining = 0
	landing_peak = elevation
	death_age = 0; exploded = false; water_shader_depth = 0; visual.replica_lead = Vector2.ZERO; visual.show(); visual.modulate = Color.WHITE; visual.material = null; visual.position = Vector2.ZERO
	hp = attributes.hp; energy = 0; shield_hp = attributes.shield
	visual.shield_visible = shield_hp > 0
	heat = 0; overheated = false; boost_heat = 0; boost_exhausted = false; cooldown = 0
	reload_remaining = 0; reload_slot = -1; respawn_remaining = 0; dp = 0; stun_remaining = 0; burn_remaining = 0
	invulnerable = 3.0
	render_accumulator = fmod(actor_id * 0.013, 1.0 / 30.0)
	parts.reset(self)
	turret_angles.clear(); clash.clear(); knockback = Vector2.ZERO; clash_ready = 0; tackle_remaining = 0; tackle_cooldown = 0; tackle_hits.clear()
	slot = _spawn_weapon_slot()
	visual.weapon_slot = slot
	arsenal.reset()
	abilities.reset()
	motor.boost_held = false; motor.boost_age = 0; motor.boost_cooldown = 0; motor.foot_clock = 0
	health.protection = 0; health.knocked_down = false; health.dp_delay = 0; health.burn_tick = 0
	visual.dead = false; visual.clock = 0; visual.attack_clip = ""; visual.state_clip = ""
	visual.attack_time = 0; visual.attack_rate = 1; visual.reset_idle()
	visual.last_work_pose = {}; tool_motion = -1
	visual.boosting = false; visual.moving = false; visual.guarding = false; visual.pose_valid = false
	motor.boost_initial_speed = 0; motor.boost_impulse_pending = false
	queue_redraw()
	set_deferred("collision_layer", 2)
	set_deferred("collision_mask", 1 if in_space else 3)

func switch_weapon(index: int) -> void:
	arsenal.switch_to(index)
func reload_weapon() -> void:
	arsenal.reload_weapon()
func try_fire() -> bool:
	return arsenal.trigger(slot)

# Collect movement inputs on their owner. Direct script fields avoid repeated
# property lookups through another node and keep the C# call scalar-only.
# Check before fetching world-space sprite transforms and walking effect
# resources. The simulation keeps these values even on remote replicas.
func has_body_effects() -> bool:
	if not presentation_active: return false
	if emergency_return_remaining >= 0 and not emergency_return_ready: return true
	if hp <= 0: return not exploded
	if invulnerable > 0 or burn_remaining > 0 or boost_exhausted or stun_remaining > 0: return true
	if tackle_remaining > 0 or not clash.is_empty() or broken_parts.has("backpack"): return true
	if not abilities.active.is_empty() or not arsenal.jobs.is_empty() or arsenal.charge_slot >= 0 or arsenal.secondary_charge_slot >= 0: return true
	const EMPTY := {}
	return hp < attributes.hp * float(model.presentation.get("lowHp", EMPTY).get("threshold", 0.3))

# Consume the native result on the owning script. Keep movement state in
# direct fields, including during prediction and when presentation is culled.
func apply_motor_output(state: int, next_heat: float) -> void:
	boosting = bool(state & Motor.Output.BOOST)
	boost_heat = next_heat
	boost_exhausted = bool(state & Motor.Output.EXHAUSTED)
	guarding = bool(state & Motor.Output.GUARD)
	var heading := facing if sfs_unit.is_empty() else body_facing()
	# Changing this transform dirties every weapon and body layer.
	if visual.rotation != heading: visual.rotation = heading
	visual.boosting = boosting
	visual.guarding = guarding or arsenal.counter_stance
	visual.moving = bool(state & Motor.Output.MOVING)

func motor_input_flags() -> int:
	var flags := 0
	if boosting: flags |= Motor.InputFlag.BOOSTING
	if boost_exhausted: flags |= Motor.InputFlag.EXHAUSTED
	if order_boost: flags |= Motor.InputFlag.PRESSED
	if motor.boost_held: flags |= Motor.InputFlag.HELD
	if in_space: flags |= Motor.InputFlag.SPACE
	if abilities.flying and not in_space: flags |= Motor.InputFlag.FLYING
	if stun_remaining > 0: flags |= Motor.InputFlag.STUNNED
	if not abilities.active.is_empty(): flags |= Motor.InputFlag.SYSTEM
	if burn_remaining > 0: flags |= Motor.InputFlag.BURNING
	if arsenal.channel_remaining > 0 or (not arsenal.jobs.is_empty() and arsenal.channeling()): flags |= Motor.InputFlag.CHANNELING
	if not arsenal.special_stage.is_empty(): flags |= Motor.InputFlag.SPECIAL
	if not clash.is_empty(): flags |= Motor.InputFlag.CLASH
	if tackle_remaining > 0: flags |= Motor.InputFlag.TACKLING
	if motor.boost_allowed: flags |= Motor.InputFlag.ALLOWED
	if order_guard and not arsenal.attacking(): flags |= Motor.InputFlag.GUARD
	if arsenal.combo >= 0: flags |= Motor.InputFlag.MELEE
	if shield_hp > 0: flags |= Motor.InputFlag.SHIELD
	if order_scoped: flags |= Motor.InputFlag.SCOPED
	if abilities.transformed and not config.get("flight_weapons",false): flags |= Motor.InputFlag.TRANSFORMED
	if drive_axes: flags |= Motor.InputFlag.DRIVE_AXES
	if motor.boost_impulse_pending: flags |= Motor.InputFlag.PENDING
	if abilities.evasion > 0: flags |= Motor.InputFlag.EVADING
	return flags

# Replication can replace the slot arrays, and callbacks can switch weapons.
# Read the final active slot only after processing bursts and reloads.
func publish_weapon_state() -> void:
	cooldown = arsenal.weapon_ready[slot]
	reload_remaining = arsenal.reloads[slot]
	heat = arsenal.heats[slot]
	overheated = arsenal.locked[slot]
	burst_left = arsenal.jobs.size()
	visual.weapon_slot = arsenal.combo_slot if arsenal.combo >= 0 else slot
	if arsenal.secondary_charge_slot >= 0 and not arsenal.plans[arsenal.secondary_charge_slot].charge_stage.is_empty():
		visual.weapon_slot = arsenal.secondary_charge_slot

# Keep hot input writes local to the owner. Target altitude and construction are
# resolved by the world between these two calls, in the original event order.
func read_steering(command: Dictionary) -> void:
	var movement: Vector2 = command.get("move", Vector2.ZERO)
	var aim: Vector2 = command.aim if command.has("aim") else Vector2.from_angle(facing)
	drive_axes = command.get("drive_axes", false) == true and not motor.vehicle.is_empty()
	if not movement.is_finite(): movement = Vector2.ZERO
	# Steering and throttle are independent. W+D must keep full forward speed.
	order_move = movement.clamp(-Vector2.ONE, Vector2.ONE) if drive_axes else movement.limit_length()
	order_aim = aim.normalized() if aim.is_finite() else Vector2.RIGHT
	order_target = command.target if command.has("target") else position + order_aim * 1000

func read_actions(command: Dictionary) -> void:
	order_zoom = clampf(float(command.get("aim_zoom", 0.5)), 0.1, 3)
	order_scoped = command.get("scoped", false) == true
	order_fire = command.get("fire", false) == true
	order_secondary = command.get("secondary", false) == true
	order_system = command.get("system", false) == true
	order_boost_system = command.get("boost_system",false) == true
	order_flight = command.get("flight", false) == true
	order_tackle = command.get("tackle", false) == true
	order_transform = command.get("transform", false) == true
	order_guard = command.get("guard", false) == true and not on_foot()
	order_boost = command.get("boost", false) == true
	# Only human controllers use directionless boost to thrust along the nose.
	if order_boost and not is_player and owner_peer == 0 and order_move.length_squared() <= 0.04:
		order_boost = false
	if order_boost and command.get("stick_boost", false):
		abilities.hold_stick_boost()

func input_prevents_idle(prev_aim: Vector2, prev_target: Vector2) -> bool:
	if order_move != Vector2.ZERO or order_fire or order_secondary or order_guard or order_scoped or order_boost \
			or order_tackle or order_system or order_flight or order_transform or tool_motion >= 0: return true
	return prev_aim.is_finite() and (prev_aim.distance_squared_to(order_aim) > 0.000001 \
			or prev_target.distance_squared_to(order_target) > 0.25)

func begin_world_step(delta: float, visible_rect: Rect2, render: bool) -> bool:
	path_refresh = maxf(0, path_refresh - delta)
	var present := render and fog_visibility > 0.0 and not awaiting_deployment and visible_rect.has_point(position)
	if presentation_active != present: presentation_active = present
	if visible != present: visible = present
	return present and hp > 0

# Every moving chassis resolves ground contact after movement. Most stay at
# equilibrium and can avoid crossing the script boundary for every field.
func resolve_height(delta: float) -> void:
	if variable_terrain and terrain_sample_position != position: UnitEnvironment.update_terrain(self)
	over_water = terrain_water
	var base := minf(0, relief.ground(position)) if relief != null else (UnitEnvironment.SHALLOW if over_water else 0.0)
	var target := base + (5.0 if boosting and stun_remaining <= 0 and not motor.tank else 1.0)
	var mounted := not sfs_unit.is_empty()
	if not mounted and not cliff_fall and not in_space and not over_water and not submerged \
			and elevation == target and environment_visual_height == elevation and collision_mask == 3 \
			and not abilities.flying and motor.vehicle_type not in UnitEnvironment.AIR_VEHICLES:
		vertical_speed = 0
		if target == 1.0: landing_peak = 1.0
		return
	UnitEnvironment.transition(self, delta, base, target, mounted)

func tick(delta: float) -> void:
	if awaiting_deployment: return
	sim_time += delta
	flash = maxf(0, flash - delta)
	invulnerable = maxf(0, invulnerable - delta)
	if hp <= 0:
		var delay := float(model.presentation.get("deathDelay", 2))
		var detonate: bool
		var next_respawn: float
		if state_kernel != null:
			var loss: PackedFloat64Array = state_kernel.wreck(delta, death_age, respawn_remaining, delay)
			death_age = loss[0]
			next_respawn = loss[1]
			detonate = loss[2] != 0
		else:
			death_age += delta
			next_respawn = maxf(0, respawn_remaining - delta)
			detonate = death_age >= delay
		if not exploded and motor.vehicle_type == "ship":
			get_parent().ship_loss.ship(get_parent(), self, death_age - delta)
		motor.brake(delta)
		if not exploded and detonate: explode()
		respawn_remaining = next_respawn
		if not exploded: visual.advance_animation(delta)
		return
	if entry_remaining > 0:
		over_water = UnitEnvironment.water_at(Session.city,position)
		var landed: bool
		if state_kernel != null:
			var drop: PackedFloat64Array = state_kernel.entry(delta, entry_remaining, Entry.SETTLE)
			entry_remaining = drop[0]
			landed = drop[1] != 0
		else:
			var previous := entry_remaining
			entry_remaining = maxf(0, entry_remaining - delta)
			landed = previous > Entry.SETTLE and entry_remaining <= Entry.SETTLE
		Entry.present(self, Entry.DROP + Entry.SETTLE - entry_remaining, 60)
		if landed: feedback.emit(self, "landing", {"height":59.0})
		if entry_remaining == 0: Entry.reset(self); invulnerable = 3
		return
	if emergency_return_remaining >= 0 and repairing_at_depot() and get_parent().is_authority:
		var station := emergency_return_destination.trim_prefix(REPAIR_PREFIX)
		if not get_parent().engineering.depot_available(self,station):
			cancel_emergency_return()
	if emergency_return_remaining >= 0:
		emergency_return_remaining = maxf(0, emergency_return_remaining - delta)
		if emergency_return_remaining <= 0:
			# Stay on the field until the authority has revalidated the chosen HQ.
			if get_parent().is_authority: get_parent()._finish_emergency_return(self)
			return
	if tackle_cooldown != 0 or tackle_remaining != 0:
		if state_kernel != null:
			var timers: PackedFloat64Array = state_kernel.tackle(delta, tackle_cooldown, tackle_remaining)
			tackle_cooldown = timers[0]
			tackle_remaining = timers[1]
		else:
			tackle_cooldown=maxf(0,tackle_cooldown-delta)
			tackle_remaining=maxf(0,tackle_remaining-delta)
	health.step(delta)
	if hp <= 0: return
	if exit_remaining > 0:
		# The initial position overlaps the parked hull. Follow the checked path
		# without move_and_slide's overlap recovery until the pilot clears it.
		position = position.lerp(exit_target, minf(delta / exit_remaining, 1.0))
		exit_remaining = maxf(0.0, exit_remaining - delta)
		if exit_remaining < 0.00001:
			position = exit_target
			exit_remaining = 0.0
		update_exit_visual()
		visual.advance_animation(delta)
		return
	if parked_by >= 0 or visual.attack_clip == "EnterPilot":
		velocity = Vector2.ZERO
		visual.advance_animation(delta)
		return
	if not clash.is_empty():
		abilities.cooldown = maxf(0,abilities.cooldown-delta); abilities.update_system(delta,false)
		UnitEnvironment.step(self,delta); return
	abilities.step(delta)
	if variable_terrain and terrain_sample_position != position: UnitEnvironment.update_terrain(self)
	if hp <= 0: return
	var start_position := position
	motor.step(delta)
	if relief != null: relief.after_move(self,start_position)
	var motor_heading := facing
	if emergency_return_remaining >= 0: facing = emergency_return_facing
	resolve_height(delta)
	arsenal.step(delta)
	# The motor applied this rotation unless an action changed the heading.
	if facing != motor_heading or abilities.evasion > 0:
		visual.rotation = body_facing() + abilities.evasion_rotation()
	visual.shield_visible = shield_hp > 0
	visual.advance_animation(delta)
	if presentation_active and (tool_motion>=0 or not visual.last_work_pose.is_empty()):
		visual.submit_work_pose()

func take_damage(amount: float, source_position: Vector2, attacker, kind: String = "shell") -> void:
	health.apply({"damage": amount, "damageComponents": {kind: amount}}, source_position, attacker)

func apply_weapon_hit(weapon: Dictionary, source_position: Vector2, attacker, shield_hit: bool = false) -> void:
	health.apply(weapon, source_position, attacker, shield_hit)

func die(attacker) -> void:
	cancel_emergency_return()
	death_age = 0; exploded = false
	hp = minf(hp, 0)
	invulnerable = 0
	abilities.cancel_on_death()
	arsenal.interrupt_artillery()
	arsenal.jobs.clear(); arsenal.combo = -1
	visual.dead = true; visual.clock = 0; visual.boosting = false
	if role_badge != null:
		role_badge.hide()
		plate.hide()
	queue_redraw()
	guarding = false; boosting = false; tackle_remaining = 0
	respawn_remaining = 10
	destroyed.emit(self, attacker)
	if hp <= -attributes.hp * 0.25 and motor.vehicle_type != "ship": explode()

func explode() -> void:
	if exploded: return
	if shield_hp > 0 and get_parent().is_authority:
		get_parent().asset_effect("Explosion_Hit_1", parts.shield_position(self), facing, is_player)
	parts.scatter(self)
	exploded = true
	visual.hide()
	if role_badge != null:
		role_badge.hide()
		plate.hide()
	queue_redraw()
	set_deferred("collision_layer", 0)
	set_deferred("collision_mask", 0)
	if not on_foot(): feedback.emit(self, "explode", {})

func shot_origin(_weapon_id: String) -> Vector2:
	visual.rotation = facing
	return visual.muzzle_position(slot)

func pilot_label() -> String:
	if parked_by >= 0: return tr("空机")
	if not network_name.is_empty():return network_name
	return Session.pilot_name if is_player else "AI-%02d" % (actor_id + 1)

func set_viewer_lock(value: bool) -> void:
	viewer_locked = value
	_sync_plate()

func _friendly() -> bool:
	var world = get_parent()
	return is_player or (world is WarBattleWorld and is_instance_valid(world.player) and team == world.player.team)

func plate_visible() -> bool:
	return hp > 0 and not fog_hidden and not silhouette and not awaiting_deployment and exit_remaining <= 0 and (_friendly() or viewer_locked)

func align_plate(factor: float) -> void:
	# Aircraft rise above the old hull on separation. Keep the plate out of the cockpit.
	var lift := minf(0.0,visual.position.y) if motor.airborne_vehicle else 0.0
	plate.position.y = lift + minf(0.0,bar_top*(factor-1.0))

func _sync_plate() -> void:
	var show_plate := plate_visible()
	if role_badge != null and (plate.visible != show_plate or role_badge.visible != show_plate):
		role_badge.visible = show_plate
		plate.visible = show_plate
		if show_plate: plate.queue_redraw()

func set_defense_bars(field: float, armor: float) -> void:
	if field_fraction == field and armor_fraction == armor: return
	field_fraction = field
	armor_fraction = armor
	if plate != null: plate.queue_redraw()

func _draw_meter(top: float, height: float, fraction: float, fill: Color, segments := 1) -> void:
	plate.draw_rect(Rect2(BAR_LEFT, top, BAR_WIDTH, height), PLATE_EDGE)
	var area := Rect2(BAR_LEFT + 1, top + 1, BAR_WIDTH - 2, height - 2)
	plate.draw_rect(area, PLATE_TRACK)
	var filled := area
	filled.size.x *= clampf(fraction, 0, 1)
	plate.draw_rect(filled, fill)
	for i in range(1, segments):
		plate.draw_rect(Rect2(area.position.x + roundf(area.size.x * i / segments), top, 1, height), PLATE_EDGE)

func _draw_caption() -> void:
	_caption_key = pilot_label()
	_caption_top = bar_top
	_caption_team = team
	var origin := Vector2(-80, _caption_top - 6)
	caption_layer.draw_string_outline(plate_font, origin, _caption_key, HORIZONTAL_ALIGNMENT_CENTER, 160, 17, 3, PLATE_EDGE)
	caption_layer.draw_string(plate_font, origin, _caption_key, HORIZONTAL_ALIGNMENT_CENTER, 160, 17, Color("baf3ff") if _caption_team == 0 else Color("ffccca"))

func _draw_plate() -> void:
	if plate_visible():
		var blue := team == 0
		var caption := pilot_label()
		if caption != _caption_key or team != _caption_team or bar_top != _caption_top:
			_caption_key = caption
			_caption_team = team
			_caption_top = bar_top
			caption_layer.queue_redraw()
		_draw_meter(bar_top, BAR_HEIGHT, hp / maxf(1, attributes.hp), Color("53e6ff") if blue else Color("ff7475"))
		var top := bar_top + BAR_HEIGHT + 1
		if field_fraction >= 0:
			_draw_meter(top, 6, field_fraction, Color("be9bff"), 8)
			top += 7
		if armor_fraction >= 0:
			_draw_meter(top, 6, armor_fraction, Color("ffc358"), 4)

func _draw() -> void:
	if hp <= 0 or silhouette: return
	if invulnerable > 0: draw_arc(Vector2.ZERO, 43, 0, TAU, 24, Color(0.6, 0.9, 1, 0.4), 2)
	if Session.settings.debug: draw_circle(Vector2.ZERO, $BodyCollision.shape.radius, Color(0.2, 1, 0.2, 0.2))

func form_config(value: bool) -> Dictionary:
	var next := config.duplicate()
	next["transformed"] = value
	if in_space and not abilities.flight_spec.is_empty() and value:
		next["flight_weapons"] = true
	else:
		next.erase("flight_weapons")
	return next

func change_form(value: bool) -> void:
	config = form_config(value)
	apply_runtime_model(Session.model(config))

func apply_runtime_model(next:Dictionary, purging := false) -> void:
	var saved:Dictionary=form_weapon_state
	var previous_slot:String=str(weapon_ids[slot]) if slot>=0 and slot<weapon_ids.size() else ""
	var previous_secondary := secondary_slot
	var previous_main := slot
	var transfer := {}
	var ejecting: bool = purging and next.purge_source.type == "ejection"
	if purging:
		if not ejecting or next.purge_source.get("preserveAmmo",false):
			transfer = preload("res://scripts/core/armor_purge.gd").match_slots(model,next,next.purge_source.get("weaponAliases",{}))
		saved = {}
	for index in range(weapon_ids.size()):
		var key = index if purging else weapon_ids[index]
		saved[key]=[ammo[index],arsenal.reserves[index],arsenal.heats[index],arsenal.locked[index],arsenal.reloads[index],arsenal.weapon_ready[index]]
	var hp_ratio:float=hp/maxf(1,attributes.hp)
	var shield_ratio:float=shield_hp/maxf(1,attributes.shield)
	if ejecting:
		# Retire damage against the old rig, before the number of slots changes.
		# Keep the sortie, pilot, location and heading. No respawn invulnerability.
		parts.reset(self)
		health.burn_tick = 0; health.burn_owner = null; health.burn_weapon = {}
		health.protection = 0; health.knocked_down = false; health.dp_delay = 0
		burn_remaining = 0; dp = 0; energy = 0
		boost_heat = 0; boost_exhausted = false; boosting = false
		motor.boost_held = false; motor.boost_age = 0; motor.boost_cooldown = 0
		motor.boost_initial_speed = 0; motor.boost_impulse_pending = false
		visual.state_clip = ""; visual.attack_time = 0; visual.reset_idle()
		order_scoped = false; order_guard = false
		hp_ratio = 1.0; shield_ratio = 1.0
	model=next
	attributes=Session.model_stats(model,config)
	hp=hp_ratio*attributes.hp;shield_hp=shield_ratio*attributes.shield
	if ejecting:
		_configure_hull()
		set_defense_bars(-1.0,-1.0)
		health.reset_field()
	motor.configure(model);abilities.refresh_specs()
	weapon_ids=model.weapons.map(func(item):return item.id)
	slot=_spawn_weapon_slot() if ejecting else weapon_ids.find(previous_slot)
	if slot<0 or not slot in model.main_slots:slot=int(model.main_slots[0]) if not model.main_slots.is_empty() else 0
	secondary_slot=int(model.secondary_slots[0]) if not model.secondary_slots.is_empty() else -1
	if purging:
		for dest in transfer:
			if transfer[dest] == previous_main and dest in model.main_slots: slot = int(dest)
			if transfer[dest] == previous_secondary and dest in model.secondary_slots: secondary_slot = int(dest)
		form_weapon_state.clear()
		turret_angles.clear()
		visual.attack_clip = ""
		visual.shield_visible = shield_hp > 0
		guarding = false
	arsenal.reset()
	for index in range(weapon_ids.size()):
		var key = transfer.get(index,-1) if purging else weapon_ids[index]
		if not saved.has(key):continue
		var row:Array=saved[key]
		ammo[index]=mini(capacity(index),int(row[0]));arsenal.reserves[index]=mini(arsenal.reserve_capacity(index),int(row[1]));arsenal.heats[index]=row[2];arsenal.locked[index]=row[3];arsenal.reloads[index]=row[4];arsenal.weapon_ready[index]=row[5]
	visual.model=model;visual.weapon_slot=slot;visual.build_model()
	if purging:
		if broken_parts.has(parts.shield_part):
			shield_hp = 0.0
			visual.shield_visible = false
		arsenal.cancel_broken_weapons()
		publish_weapon_state()
		reload_slot = slot if reload_remaining > 0 else -1
		visual.last_flags = -1
		visual.pose_valid = false

var plate_tick := -1
var last_ui_team := -1
var last_ui_hp := -INF
var last_ui_invulnerable := false
var last_ui_silhouette := false
var last_ui_debug := false
func _process(_delta: float) -> void:
	if not presentation_active: return
	# At high display rates an unchanged actor can be submitted several times
	# between ticks. Lock changes bypass this gate via set_viewer_lock().
	var current := Engine.get_physics_frames()
	if current == plate_tick and hp == last_ui_hp and team == last_ui_team and silhouette == last_ui_silhouette: return
	plate_tick = current
	_sync_plate()
	var shielded := invulnerable > 0
	var lost := (last_ui_hp <= 0) != (hp <= 0)
	var redraw_base: bool = lost or shielded != last_ui_invulnerable or silhouette != last_ui_silhouette or Session.settings.debug != last_ui_debug
	if redraw_base or hp != last_ui_hp or team != last_ui_team:
		if plate.visible and (team != last_ui_team or hp != last_ui_hp): plate.queue_redraw()
		last_ui_team = team
		last_ui_hp = hp
		last_ui_invulnerable = shielded
		last_ui_silhouette = silhouette
		last_ui_debug = Session.settings.debug
		if redraw_base: queue_redraw()

# Keep column order in sync with snapshot_schema.ACTOR_FIELDS.
func snapshot_columns() -> Array:
	return [heat,
		overheated,
		velocity,
		facing,
		hp,
		energy,
		shield_hp,
		dp,
		boost_heat,
		boost_exhausted,
		slot,
		secondary_slot,
		ammo.duplicate(),
		cooldown,
		reload_remaining,
		reload_slot,
		respawn_remaining,
		death_age,
		exploded,
		entry_remaining,
		elevation,
		submerged,
		over_water,
		in_space,
		boosting,
		guarding,
		stun_remaining,
		burn_remaining,
		broken_parts.duplicate(),
		turret_angles.duplicate(),
		invulnerable,
		preload("res://scripts/network/snapshot_schema.gd").clash_value(clash),
		order_target,
		order_aim,
		order_zoom,
		order_scoped,
		tackle_remaining,
		tackle_cooldown,
		tackle_direction,
		emergency_return_remaining,
		emergency_return_ready,
		awaiting_deployment]
