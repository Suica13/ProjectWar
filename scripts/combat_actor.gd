extends CharacterBody2D
signal fired(actor, origin, direction, weapon_data)
signal destroyed(actor, attacker)
signal feedback(actor, event, details)
const Visual = preload("res://scripts/gm_visual.gd")
const Motor = preload("res://scripts/components/unit_motor.gd")
const Arsenal = preload("res://scripts/components/weapon_controller.gd")
const Health = preload("res://scripts/components/unit_health.gd")
const Entry = preload("res://scripts/components/unit_entry.gd")
var entry_remaining := 0.0
const UnitEnvironment = preload("res://scripts/components/unit_environment.gd")
var vertical_speed := 0.0
var submerged := false
var over_water := false
var in_space := false
var silhouette := false
var elevation := 1.0
const RADIUS := 30.0
var team := 0
var is_player := false
var config: Dictionary
var model: Dictionary
var attributes: Dictionary
var hp := 0.0
var energy := 0.0
var shield_hp := 0.0
var facing := 0.0
var slot := 1
var secondary_slot := -1
var weapon_ids: Array = []
var ammo: Array = []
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
var visual
var motor
var arsenal
var health
var abilities
var order_system := false
var order_boost_system := false
var order_flight := false
var order_transform := false
var clash: Dictionary = {}
var clash_ready := 0.0
var knockback := Vector2.ZERO
var guarding := false
var boosting := false
var dp := 0.0
var stun_remaining := 0.0
var burn_remaining := 0.0
var broken_parts: Dictionary = {}
var turret_angles: Dictionary = {}
var order_move := Vector2.ZERO
var order_aim := Vector2.RIGHT
var order_target := Vector2.ZERO
var order_zoom := 0.5
var order_fire := false
var order_secondary := false
var order_boost := false
var order_guard := false
var path := PackedVector2Array()
var path_refresh := 0.0
var flash := 0.0
var invulnerable := 0.0
var presentation_active := true
var actor_id := 0
var spawn_index := 0
var render_accumulator := 0.0
var sim_time := 0.0
var fire_held: bool:
	get: return arsenal.primary_held if arsenal != null else false

func _ready() -> void:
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
	configure(config)

func configure(loadout: Dictionary) -> void:
	config = loadout.duplicate(true)
	model = Session.model(config)
	attributes = Session.stats(config)
	motor.configure(model)
	weapon_ids = model.weapons.map(func(item): return item.id)
	var mains: Array = model.main_slots
	slot = int(mains[1] if mains.size() > 1 else mains[0]) if not mains.is_empty() else 0
	secondary_slot = int(model.secondary_slots[0]) if not model.secondary_slots.is_empty() else -1
	arsenal.reset(); abilities.reset()
	visual.model = model
	visual.weapon_slot = slot
	visual.build_model()
	var vehicle: Dictionary = model.unit.get("vehicleController", {})
	set_deferred("collision_mask", 2 if vehicle.get("type", "") in ["aircraft", "ship"] else 3)
	restore()
	reset_physics_interpolation()

func weapon_data(index: int = -1) -> Dictionary:
	return arsenal.weapon(slot if index < 0 else index)
func capacity(index: int) -> int:
	return arsenal.capacity(index)
func restore() -> void:
	vertical_speed = 0; submerged = false; over_water = false; silhouette = false; in_space = Session.city.get("environment", "") == "space"
	elevation = float(model.unit.get("vehicleController", {}).get("flightHeight", 1)); entry_remaining = 0
	death_age = 0; exploded = false; visual.show(); visual.modulate = Color.WHITE; visual.position = Vector2.ZERO
	hp = attributes.hp; energy = attributes.en; shield_hp = attributes.shield
	heat = 0; overheated = false; boost_heat = 0; boost_exhausted = false; cooldown = 0
	reload_remaining = 0; reload_slot = -1; respawn_remaining = 0; dp = 0; stun_remaining = 0; burn_remaining = 0
	invulnerable = 3.0
	render_accumulator = fmod(actor_id * 0.013, 1.0 / 30.0)
	broken_parts.clear(); turret_angles.clear(); clash.clear(); knockback = Vector2.ZERO; clash_ready = 0
	arsenal.reset()
	abilities.reset()
	motor.boost_held = false; motor.boost_age = 0; motor.boost_cooldown = 0; motor.foot_clock = 0
	health.protection = 0; health.knocked_down = false; health.dp_delay = 0; health.burn_tick = 0
	visual.dead = false; visual.clock = 0; visual.attack_clip = ""; visual.state_clip = ""
	set_deferred("collision_layer", 2)

func switch_weapon(index: int) -> void:
	arsenal.switch_to(index)
func reload_weapon() -> void:
	arsenal.reload_weapon()
func try_fire() -> bool:
	return arsenal.trigger(slot)

func tick(delta: float) -> void:
	sim_time += delta
	flash = maxf(0, flash - delta)
	invulnerable = maxf(0, invulnerable - delta)
	if hp <= 0:
		death_age += delta
		if not exploded and death_age >= float(model.presentation.get("deathDelay", 2)):
			exploded = true; visual.hide(); feedback.emit(self, "explode", {})
		respawn_remaining = maxf(0, respawn_remaining - delta)
		if presentation_active: visual.update_pose(delta)
		return
	if entry_remaining > 0:
		over_water = UnitEnvironment.water_at(Session.city,position)
		var previous := entry_remaining
		entry_remaining = maxf(0, entry_remaining - delta)
		Entry.present(self, Entry.DROP + Entry.SETTLE - entry_remaining, 60)
		if previous > Entry.SETTLE and entry_remaining <= Entry.SETTLE: feedback.emit(self, "landing", {})
		if entry_remaining == 0: Entry.reset(self); invulnerable = 3
		return
	health.step(delta)
	if hp <= 0: return
	if not clash.is_empty():
		abilities.cooldown = maxf(0,abilities.cooldown-delta); abilities.update_system(delta,false)
		UnitEnvironment.step(self,delta); return
	abilities.step(delta)
	if hp <= 0: return
	motor.step(delta)
	UnitEnvironment.step(self,delta)
	arsenal.step(delta)
	visual.shield_visible = shield_hp > 0
	render_accumulator += delta
	if presentation_active and render_accumulator >= 1.0 / 60.0 - 0.00001:
		visual.update_pose(render_accumulator)
		render_accumulator = 0
		queue_redraw()
	elif not presentation_active:
		visual.clock += delta
		if not visual.attack_clip.is_empty(): visual.attack_time += delta * visual.attack_rate
		render_accumulator = 0

func take_damage(amount: float, source_position: Vector2, attacker, kind: String = "shell") -> void:
	health.apply({"damage": amount, "damageComponents": {kind: amount}}, source_position, attacker)

func apply_weapon_hit(weapon: Dictionary, source_position: Vector2, attacker, shield_hit: bool = false) -> void:
	health.apply(weapon, source_position, attacker, shield_hit)

func die(attacker) -> void:
	death_age = 0; exploded = false
	hp = 0
	abilities.cancel_on_death()
	velocity = Vector2.ZERO
	arsenal.jobs.clear(); arsenal.combo = -1
	visual.dead = true; visual.clock = 0; visual.boosting = false
	guarding = false; boosting = false
	respawn_remaining = 10
	set_deferred("collision_layer", 0)
	destroyed.emit(self, attacker)

func shot_origin(_weapon_id: String) -> Vector2:
	visual.rotation = facing
	visual.update_pose(0)
	return visual.muzzle_position(slot)

func _draw() -> void:
	if hp <= 0: return
	if Session.settings.shadows and not submerged and not silhouette and not in_space:
		draw_set_transform(Vector2(10, 12), 0, Vector2(1, 0.55)); draw_circle(Vector2.ZERO, 38, Color(0, 0, 0, 0.25)); draw_set_transform(Vector2.ZERO)
	if silhouette: return
	var color := Color("69d6ef") if team == 0 else Color("f97879")
	draw_arc(Vector2.ZERO, 38, 0, TAU, 24, color, 1.5)
	draw_rect(Rect2(-35, -65, 70, 4), Color("101c27"))
	draw_rect(Rect2(-35, -65, 70 * hp / maxf(1, attributes.hp), 4), color)
	if invulnerable > 0: draw_arc(Vector2.ZERO, 43, 0, TAU, 24, Color(0.6, 0.9, 1, 0.4), 2)
	if flash > 0: draw_circle(Vector2.ZERO, 35, Color(1, 0.6, 0.4, flash * 3))
	if Session.settings.debug: draw_circle(Vector2.ZERO, RADIUS, Color(0.2, 1, 0.2, 0.2))

func change_form(value: bool) -> void:
	var saved_ammo := {}
	for index in range(weapon_ids.size()): saved_ammo[weapon_ids[index]] = ammo[index]
	config["transformed"] = value
	model = Session.model(config)
	motor.configure(model)
	weapon_ids = model.weapons.map(func(item): return item.id)
	var mains: Array = model.main_slots
	slot = int(mains[1] if mains.size() > 1 else mains[0]) if not mains.is_empty() else 0
	secondary_slot = int(model.secondary_slots[0]) if not model.secondary_slots.is_empty() else -1
	arsenal.reset()
	for index in range(weapon_ids.size()): ammo[index] = mini(capacity(index), int(saved_ammo.get(weapon_ids[index], capacity(index))))
	visual.model = model; visual.weapon_slot = slot; visual.build_model()
