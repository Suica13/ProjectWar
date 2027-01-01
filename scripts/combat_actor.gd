class_name WarCombatActor
extends CharacterBody2D
signal fired(actor, origin, direction, weapon_data)
signal destroyed(actor, attacker)
signal feedback(actor, event, details)
var state_kernel: RefCounted = preload("res://scripts/core/battle_backend.gd").required("WarUnitState")
var combat_view: Dictionary = state_kernel.view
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
static var _split_callsigns := not OS.get_cmdline_user_args().has("--individual-draw")
var _caption_outline := RID()
var _caption_key := ""
var _caption_team := -1
var _caption_top := INF
var role_badge: Control
var viewer_locked := false:
	set(value):
		if viewer_locked == value: return
		viewer_locked = value
		state_kernel.viewer_locked = value
		state_kernel.invalidate_plate()
# Viewer-local result. Keep it out of combat and replicated state.
var fog_hidden := false:
	set(value):
		if fog_hidden == value: return
		fog_hidden = value
		state_kernel.invalidate_plate()
var fog_visibility: float:
	get: return combat_view.fog_visibility
	set(value): state_kernel.fog_visibility = value

# Targeting and plates lose contact immediately. Only the artwork crossfades.
func set_fog(hidden: bool, delta: float, instant: bool) -> void:
	var goal := 0.0 if hidden else 1.0
	if hidden != fog_hidden:
		fog_hidden = hidden
		if hidden and plate != null: plate.hide()
	if fog_visibility == goal: return
	fog_visibility = goal if instant else move_toward(fog_visibility,goal,delta / (0.15 if hidden else 0.23))
	modulate.a = smoothstep(0.0,1.0,fog_visibility)

# Optional durability fractions, negative when the unit lacks this defense.
var field_fraction := -1.0
var armor_fraction := -1.0
var entry_remaining: float:
	get: return combat_view.entry_remaining
	set(value): state_kernel.entry_remaining = value
var awaiting_deployment: bool:
	get: return combat_view.awaiting_deployment
	set(value): state_kernel.awaiting_deployment = value
var parked_by: int:
	get: return combat_view.parked_by
	set(value): state_kernel.parked_by = value
const EXIT_WALK_TIME := 0.5
var exit_remaining: float:
	get: return combat_view.exit_remaining
	set(value): state_kernel.exit_remaining = value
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
var emergency_return_remaining: float:
	get: return combat_view.emergency_return_remaining
	set(value): state_kernel.emergency_return_remaining = value
var emergency_return_facing := 0.0
var emergency_return_destination := ""
var emergency_return_ready: bool:
	get: return state_kernel.emergency_return_ready
	set(value): state_kernel.emergency_return_ready = value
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
var terrain_kind: String:
	get: return state_kernel.terrain_kind
	set(value): state_kernel.terrain_kind = value
var environment_visual_height: float:
	get: return state_kernel.environment_visual_height
	set(value): state_kernel.environment_visual_height = value
var terrain_water: bool:
	get: return state_kernel.terrain_water
	set(value): state_kernel.terrain_water = value
var variable_terrain: bool:
	get: return combat_view.variable_terrain
	set(value): state_kernel.variable_terrain = value
var vertical_speed: float:
	get: return state_kernel.vertical_speed
	set(value): state_kernel.vertical_speed = value
var submerged: bool:
	get: return combat_view.submerged
	set(value): state_kernel.submerged = value
var over_water: bool:
	get: return state_kernel.over_water
	set(value): state_kernel.over_water = value
var in_space: bool:
	get: return combat_view.in_space
	set(value): state_kernel.in_space = value
var silhouette := false:
	set(value):
		if silhouette == value: return
		silhouette = value
		state_kernel.silhouette = value
		state_kernel.invalidate_plate()
var water_shader_depth: int:
	get: return state_kernel.water_shader_depth
	set(value): state_kernel.water_shader_depth = value
var supplying: bool:
	get: return state_kernel.supplying
	set(value): state_kernel.supplying = value
var landing_peak: float:
	get: return state_kernel.landing_peak
	set(value): state_kernel.landing_peak = value
const Relief = preload("res://scripts/maps/battle_relief.gd")
var relief: Relief
var cliff_fall: bool:
	get: return state_kernel.cliff_fall
	set(value): state_kernel.cliff_fall = value
var cliff_altitude: float:
	get: return state_kernel.cliff_altitude
	set(value): state_kernel.cliff_altitude = value # Absolute height during a fall, independent of sprite clearance.
var elevation: float:
	get: return combat_view.elevation
	set(value): state_kernel.elevation = value
var cargo = null:
	set(value):
		cargo = value
		state_kernel.carrying = value != null
const RADIUS := 30.0
const PILOT_RADIUS := 11.0
var team: int:
	get: return combat_view.team
	set(value): state_kernel.team = value
var owner_peer: int:
	get: return combat_view.owner_peer
	set(value): state_kernel.owner_peer = value
var network_name:=""
var is_player: bool:
	get: return combat_view.is_player
	set(value): state_kernel.is_player = value
var config: Dictionary
var model: Dictionary:
	set(value):
		model = value
		state_kernel.smoke_threshold = float(value.get("presentation", {}).get("lowHp", {}).get("threshold", 0.3))
var attributes: Dictionary:
	set(value):
		attributes = value
		state_kernel.maximum_hp = float(value.get("hp",1))
var hp: float:
	get: return combat_view.hp
	set(value): state_kernel.hp = value
# Reserved for protocol 5 snapshot compatibility; EN is no longer a unit stat.
var energy := 0.0
var shield_hp: float:
	get: return combat_view.shield_hp
	set(value): state_kernel.shield_hp = value
var facing: float:
	get: return combat_view.facing
	set(value): state_kernel.facing = value
var slot: int:
	get: return combat_view.slot
	set(value): state_kernel.slot = value
var secondary_slot: int:
	get: return combat_view.secondary_slot
	set(value): state_kernel.secondary_slot = value
var tool_motion := -1.0:
	set(value):
		tool_motion = value
		state_kernel.tool_motion = value
var weapon_ids: Array = []
var ammo: Array = []:
	get:
		if arsenal != null: arsenal.observe_ammo()
		return ammo
	set(value):
		if arsenal != null: arsenal.observe_ammo()
		ammo = value
		if arsenal != null: arsenal.columns_changed = true
var heat: float:
	get: return state_kernel.heat
	set(value): state_kernel.heat = value
var overheated: bool:
	get: return state_kernel.overheated
	set(value): state_kernel.overheated = value
var boost_heat: float:
	get: return combat_view.boost_heat
	set(value): state_kernel.boost_heat = value
var boost_exhausted: bool:
	get: return combat_view.boost_exhausted
	set(value): state_kernel.boost_exhausted = value
var cooldown: float:
	get: return state_kernel.cooldown
	set(value): state_kernel.cooldown = value
var reload_remaining: float:
	get: return state_kernel.reload_remaining
	set(value): state_kernel.reload_remaining = value
var reload_slot := -1
var respawn_remaining: float:
	get: return state_kernel.respawn_remaining
	set(value): state_kernel.respawn_remaining = value
var death_age: float:
	get: return state_kernel.death_age
	set(value): state_kernel.death_age = value
var exploded: bool:
	get: return combat_view.exploded
	set(value): state_kernel.exploded = value
var burst_left: int:
	get: return state_kernel.burst_left
	set(value): state_kernel.burst_left = value
var visual: Visual
var motor: Motor
# The rider keeps its own weapons, pilot and sortie. Only locomotion is borrowed.
var sfs_unit: Dictionary = {}:
	set(value):
		sfs_unit = value
		state_kernel.mount_info = value

func body_facing() -> float:
	return state_kernel.body_facing()

var arsenal: Arsenal
var health: Health
var abilities: Abilities
var defeat_weapon: Dictionary = {}
var order_system: bool:
	get: return combat_view.order_system
	set(value): state_kernel.order_system = value
var order_boost_system: bool:
	get: return combat_view.order_boost_system
	set(value): state_kernel.order_boost_system = value
var order_flight: bool:
	get: return combat_view.order_flight
	set(value): state_kernel.order_flight = value
var order_transform: bool:
	get: return combat_view.order_transform
	set(value): state_kernel.order_transform = value
# Both clients and authority can replace the record. A clear mutates the
# shared dictionary, only a replacement needs to rebind the reference.
var clash: Dictionary = state_kernel.clash:
	set(value):
		clash = value
		state_kernel.clash = value
var clash_ready := 0.0
var tackle_remaining: float:
	get: return state_kernel.tackle_remaining
	set(value): state_kernel.tackle_remaining = value
var tackle_cooldown: float:
	get: return state_kernel.tackle_cooldown
	set(value): state_kernel.tackle_cooldown = value
var tackle_direction: float:
	get: return combat_view.tackle_direction
	set(value): state_kernel.tackle_direction = value
var tackle_hits: Dictionary = {}
var order_tackle: bool:
	get: return combat_view.order_tackle
	set(value): state_kernel.order_tackle = value
var knockback: Vector2:
	get: return combat_view.knockback
	set(value): state_kernel.knockback = value
var guarding: bool:
	get: return combat_view.guarding
	set(value): state_kernel.guarding = value
var boosting: bool:
	get: return combat_view.boosting
	set(value): state_kernel.boosting = value
var dp: float:
	get: return combat_view.dp
	set(value): state_kernel.dp = value
var stun_remaining: float:
	get: return combat_view.stun_remaining
	set(value): state_kernel.stun_remaining = value
var burn_remaining: float:
	get: return combat_view.burn_remaining
	set(value): state_kernel.burn_remaining = value
var broken_parts: Dictionary = {}:
	set(value):
		broken_parts = value
		state_kernel.part_damage = value
var parts := preload("res://scripts/components/unit_parts.gd").new()
var turret_angles: Dictionary = state_kernel.turret_angles:
	set(value):
		turret_angles = value
		state_kernel.turret_angles = value
var order_move: Vector2:
	get: return combat_view.order_move
	set(value): state_kernel.order_move = value
var drive_axes: bool:
	get: return combat_view.drive_axes
	set(value): state_kernel.drive_axes = value
var order_aim: Vector2:
	get: return combat_view.order_aim
	set(value): state_kernel.order_aim = value
var order_target: Vector2:
	get: return combat_view.order_target
	set(value): state_kernel.order_target = value
var aim_altitude := INF # Free aim samples the cursor tile when firing.
var order_zoom: float:
	get: return combat_view.order_zoom
	set(value): state_kernel.order_zoom = value
var order_scoped: bool:
	get: return combat_view.order_scoped
	set(value): state_kernel.order_scoped = value
var order_fire: bool:
	get: return combat_view.order_fire
	set(value): state_kernel.order_fire = value
var order_secondary: bool:
	get: return combat_view.order_secondary
	set(value): state_kernel.order_secondary = value
var order_boost: bool:
	get: return combat_view.order_boost
	set(value): state_kernel.order_boost = value
var order_guard: bool:
	get: return combat_view.order_guard
	set(value): state_kernel.order_guard = value
var path := PackedVector2Array()
var path_refresh: float:
	get: return state_kernel.path_refresh
	set(value): state_kernel.path_refresh = value
var flash: float:
	get: return state_kernel.flash
	set(value): state_kernel.flash = value
var invulnerable: float:
	get: return state_kernel.invulnerable
	set(value): state_kernel.invulnerable = value
var _batched_view := false
var presentation_active: bool:
	get: return combat_view.presentation_active
	set(value):
		if combat_view.presentation_active == value: return
		state_kernel.presentation_active = value
		# The battle world still ticks simulation. Only per-render-frame presentation sleeps.
		if not _batched_view:
			set_process(value)
			if is_instance_valid(visual): visual.set_process(value)
		if value:
			state_kernel.invalidate_plate()
			if is_instance_valid(visual): visual.last_pose_window = -1
			queue_redraw()
var actor_id: int:
	get: return combat_view.actor_id
	set(value): state_kernel.actor_id = value
var spawn_index := 0
var render_accumulator := 0.0
var sim_time: float:
	get: return state_kernel.sim_time
	set(value): state_kernel.sim_time = value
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
	caption_layer.z_index = 2 if _split_callsigns else 1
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
	role_badge.set("split_symbol", _split_callsigns)
	role_badge.hide()
	role_badge.use_parent_material = true
	role_badge.z_index = caption_layer.z_index + 1
	plate.add_child(role_badge)
	configure(config)

var form_weapon_state:Dictionary={}
func configure(loadout: Dictionary, draft: Dictionary = {}) -> void:
	_batched_view = get_parent() is WarBattleWorld
	if _batched_view:
		set_process(false)
		visual.set_process(false)
	state_kernel.invalidate_plate()
	state_kernel.bind_unit(self, motor, health, abilities, arsenal, visual, relief, Entry.SETTLE, abilities.EVASION_DURATION)
	tool_motion = -1.0
	form_weapon_state.clear();set_meta("authored_system_form",false)
	state_kernel.bind_surface(get_parent().simulation if _batched_view else null, Session.city, UnitEnvironment.SHALLOW, Relief.HIGH_AIR)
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

# Replication can replace the slot arrays, and callbacks can switch weapons.
# Read the final active slot only after processing bursts and reloads.
func publish_weapon_state(display_slot: int = -1) -> void:
	state_kernel.publish_panel()
	if display_slot >= 0:
		visual.weapon_slot = display_slot
		return
	visual.weapon_slot = arsenal.combo_slot if arsenal.combo >= 0 else slot
	if arsenal.secondary_charge_slot >= 0 and not arsenal.plans[arsenal.secondary_charge_slot].charge_stage.is_empty():
		visual.weapon_slot = arsenal.secondary_charge_slot

func read_steering(command: Dictionary) -> void:
	state_kernel.read_steering(command, position, not motor.vehicle.is_empty())

func read_actions(command: Dictionary) -> void:
	state_kernel.read_actions(command, on_foot())

func input_prevents_idle(prev_aim: Vector2, prev_target: Vector2) -> bool:
	return state_kernel.prevents_idle(prev_aim, prev_target, tool_motion)

func resolve_height(delta: float) -> void:
	state_kernel.resolve_height(delta)

func _present_surface(viewer: WarCombatActor) -> void:
	UnitEnvironment.present(self, viewer)

func tick(delta: float) -> void:
	state_kernel.tick(delta)

func _validate_depot() -> void:
	if repairing_at_depot() and get_parent().is_authority:
		var station := emergency_return_destination.trim_prefix(REPAIR_PREFIX)
		if not get_parent().engineering.depot_available(self,station):
			cancel_emergency_return()

func _present_loss(delta: float) -> float:
	if not exploded and motor.vehicle_type == "ship":
		get_parent().ship_loss.ship(get_parent(), self, death_age - delta)
	return float(model.presentation.get("deathDelay", 2))

func _present_entry(landed: bool) -> void:
	over_water = UnitEnvironment.water_at(Session.city,position)
	Entry.present(self, Entry.DROP + Entry.SETTLE - entry_remaining, 60)
	if landed: feedback.emit(self, "landing", {"height":59.0})
	if entry_remaining == 0: Entry.reset(self)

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
	arsenal.clear_pending(); arsenal.combo = -1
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

func _release_caption_outline() -> void:
	if _caption_outline.is_valid():
		RenderingServer.free_rid(_caption_outline)
		_caption_outline = RID()

func _draw_caption() -> void:
	_caption_key = pilot_label()
	_caption_top = bar_top
	_caption_team = team
	var origin := Vector2(-80, _caption_top - 6)
	# Glyphs and outlines use different font atlas pages. Submit all outlines
	# one band below the fills instead of switching pages twice per callsign.
	# The child canvas item inherits motion, visibility, fades and material.
	if _split_callsigns:
		if not _caption_outline.is_valid():
			_caption_outline = RenderingServer.canvas_item_create()
			RenderingServer.canvas_item_set_parent(_caption_outline, caption_layer.get_canvas_item())
			RenderingServer.canvas_item_set_use_parent_material(_caption_outline, true)
			RenderingServer.canvas_item_set_z_index(_caption_outline, -1)
			caption_layer.tree_exiting.connect(_release_caption_outline, CONNECT_ONE_SHOT)
		else:
			RenderingServer.canvas_item_clear(_caption_outline)
		plate_font.draw_string_outline(_caption_outline, origin, _caption_key, HORIZONTAL_ALIGNMENT_CENTER, 160, 17, 3, PLATE_EDGE)
	else:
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
	else:
		health.configure_recovery()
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

func _process(_delta: float) -> void:
	if not presentation_active: return
	var world := get_parent()
	var viewer_team: int = world.player.team if world is WarBattleWorld and is_instance_valid(world.player) else -1
	state_kernel.present_plate(viewer_team, Session.settings.debug)

func _refresh_plate(health_changed: bool) -> void:
	_sync_plate()
	if health_changed and plate.visible: plate.queue_redraw()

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
