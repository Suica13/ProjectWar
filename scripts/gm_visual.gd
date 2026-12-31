extends Node2D
const Rig = preload("res://scripts/core/unit_rig.gd")
const EMPTY_SPEC := {}
var rig_rest: Dictionary = {}
var rig_pose: Dictionary = {}
var battle_rig: Rig.BattleRig
var native_layers: RefCounted
var native_shadows := false
var battle_frame: Rig.PoseFrame
var submitted_frame: Rig.PoseFrame
var timed_transforms: Array[LayerTransform] = []
var active_transforms: Array[LayerTransform] = []
var blade_layers: Array = []
var blade_sources := {}
const HammerThrow = preload("res://scripts/rendering/hammer_throw.gd")
var hammer: HammerThrow
const RotaryBarrel = preload("res://scripts/rendering/rotary_barrel.gd")
var rotor: RotaryBarrel
const EnergySaber = preload("res://scripts/rendering/energy_saber.gd")
var energy_sabers: Dictionary = {}
const ChargeAura = preload("res://scripts/rendering/saber_charge.gd")
var heat_charge: ChargeAura
var strike_limbs := {}
var hierarchical := false
var rig_batch_active := false

const VisualRules = preload("res://scripts/core/weapon_visual_rules.gd")
const EMPTY_HANDS := {"id":"", "type":""}
const PaintRules = preload("res://scripts/network/unit_paints.gd")

const PoseSampler = preload("res://scripts/core/pose_sampler.gd")
class Sample:
	var pose: Dictionary
	var clip_key: String
	var frame: int
	func _init(sampler: PoseSampler, index: int):
		pose = sampler.at_frame(index)
		clip_key = sampler.clip_key
		frame = index

var last_sample: Sample
var default_legacy := true
var mixed_upper: Sample
var mixed_lower: Sample
var mixed_frame: Rig.PoseFrame
const POSE_CACHE_LIMIT := 8192
static var pose_cache: Dictionary = {}
static var pose_keys: Array[Vector2i] = []
static var pose_cursor := 0
static var shared_clips: Dictionary = {}
static var next_animation_id := 0
var local_clips: Dictionary = {}
# Common locomotion loops reuse the exact immutable results of the normal
# sampler and rig. Never retain an unlimited set of attack or editor clips.
var locomotion_frames := {}
var last_locomotion := ""
var locomotion_clip: PoseSampler
var locomotion_track: Array = []
var layers: Array = []
var sprites: Dictionary = {}
var sprite_pool:Array[Sprite2D]=[]
var layer_specs: Dictionary = {}
var muzzle_layer_aliases: Dictionary = {}
class LayerTransform:
	var x: float
	var y: float
	var direction: float
	var offset: Vector2
	var height: float
	var rotation: float
	var scale: Vector2
	var frame: int
	var animated: bool
	var fps: float
	var movement_only: bool
	var sprite: Sprite2D
	var batch_slot := -1
	var index: int
	var mounted: bool
	var last_x := INF
	var last_y: float
	var last_angle: float
	var last_height: float
	var rotated_offset: Vector2

	func _init(base: Dictionary, layer: Dictionary, target: Sprite2D, rig: Rig.BattleRig):
		sprite = target
		if rig != null: index = rig.offsets.get(layer.bone, 0)
		mounted = VisualRules.mode(layer) == "mount"
		x = float(base.get("x", 0))
		y = float(base.get("y", 0))
		direction = Rig.angle(base)
		var delta: Dictionary = layer.get("offset", EMPTY_SPEC)
		offset = Vector2(float(delta.get("y", 0)), float(delta.get("x", 0)))
		height = float(layer.get("height", 0))
		rotation = deg_to_rad(float(layer.get("rotation", 0)))
		scale = Vector2(float(layer.get("scaleX", 1)), float(layer.get("scaleY", 1))) * float(layer.get("scale", 1))
		frame = int(layer.get("frame", 0))
		animated = layer.has("frameFps")
		fps = float(layer.get("frameFps", 0))
		movement_only = layer.get("frameWhileMoving", layer.get("onlyAnimateWhenMoving", false))

	# Collision and muzzle sampling must not move one sprite ahead of its
	# neighbours while the display is holding a previous animation frame.
	func contact_transform(values: PackedFloat64Array) -> Transform2D:
		var angle := deg_to_rad(direction + values[index + 2])
		var center := Vector2(y + values[index + 1], x + values[index] - height - values[index + 3])
		return Transform2D(angle + PI / 2 + rotation, scale, 0.0, center + offset.rotated(angle))

	# Battle frames use the same double precision composition as the editor.
	func submit(values: PackedFloat64Array, time: float, walking: bool) -> void:
		if not mounted and (animated or movement_only):
			var next := int(time * fps) % sprite.hframes if animated else frame
			if movement_only and not walking: next = 0
			if sprite.frame != next: sprite.frame = next
		var dx := values[index]
		var dy := values[index+1]
		var turn := values[index+2]
		var lift := values[index+3]
		if dx == last_x and dy == last_y and turn == last_angle and lift == last_height: return
		if turn != last_angle or last_x == INF:
			last_angle = turn
			var angle := deg_to_rad(direction + turn)
			rotated_offset = offset.rotated(angle)
			sprite.rotation = angle + PI/2 + rotation
		last_x = dx
		last_y = dy
		last_height = lift
		sprite.position = Vector2(y + dy, x + dx - height - lift) + rotated_offset

var compiled: Dictionary = {}
var shield_layers: Array = []
var render_layers: Array = []
var revealed_layers: Array[Sprite2D] = []
var shadow_layers:Array=[]
var active_layers: Array = []
var last_art_key:=-1
var last_display:=-1
# Battle loadouts are immutable until build_model(). Keep editor previews
# on the live dictionaries, including their per-stage display overrides.
class WeaponArt:
	var ready:int
	var attack:int
	var uses_attack:bool
	func _init(weapon:Dictionary):
		ready=int(weapon.get("readyDisplayIndex",weapon.get("displayIndex",0)))
		attack=int(weapon.get("displayIndex",ready))
		uses_attack=weapon.has("attackTextures")

var weapon_art:Array[WeaponArt]=[]
var attack_controls_visibility := false
var mounted_variants := {}
var last_visibility: Dictionary = {}
var last_parts := {}
# Per-visual draw lists reference only this model's layers. Keep texture paths,
# never textures, so live paint changes do not require flushing animation data.
var draw_lists := {}
class DrawList:
	var layers: Array = []
	var bindings: Array[LayerTransform] = []
	var orders: Array[int] = []
	var paths: Array[String] = []
	var hidden: Array[Sprite2D] = []
	var timed: Array[LayerTransform] = []
	var active: Array[LayerTransform] = []
	var slots := PackedInt32Array()

var last_flags := -1
const SHIELD := 1
const MOVING := 2
const THRUST := 4
const SUSTAINED := 8
const LANDED := 16
const ARTILLERY := 32
const VISOR_CLOSED := 64
const LEFT_WRIST := 128
const RIGHT_WRIST := 256
const HAMMER_OUT := 512
const SUBMERGED := 1024
const SCOPE_ACTIVE := 2048
const POD_OPEN := 4096
const ANCHOR_LEFT := 8192
const ANCHOR_RIGHT := 16384
const SensorFlash = preload("res://scripts/rendering/pilot_sensor_flash.gd")
var sensor_flash: SensorFlash
const SensorLed = preload("res://scripts/rendering/sensor_led.gd")
var sensor_leds: Dictionary = {}
const LedMasks = preload("res://scripts/rendering/led_masks.gd")
var lights_bound := false
var pilot_exhaust: Sprite2D
const VISIBILITY_FLAGS := {"visorClosed": VISOR_CLOSED, "moving": MOVING, "thrustActive": THRUST, "sustainedThrust": SUSTAINED, "onLand": LANDED, "artilleryActive": ARTILLERY, "submerged": SUBMERGED, "scopeActive":SCOPE_ACTIVE, "podOpen":POD_OPEN, "anchorLeftOut":ANCHOR_LEFT, "anchorRightOut":ANCHOR_RIGHT}
var visibility_mask := SHIELD
var track_ammo := false
var last_layer_pose: Dictionary = {}
var last_texture_paths: Dictionary = {}
var last_submit_tick := -1
# A zero-time redraw after the simulation already advanced this clip does not
# need to process input, idle delay, clock and recoil for a second time.
var advanced_at_tick := -1
var evaluated_pose_key := 0
var evaluated_at := -INF
var pose_valid := false
var primary_id := "EF_BeamSprayGun"
var weapon_slot := 0
var shield_visible := true
var boosting := false:
	get: return boosting and (actor == null or actor.sfs_unit.is_empty())
var moving := false:
	get: return moving and (actor == null or actor.sfs_unit.is_empty())
# Detached previews have no actor to provide terrain contact.
var preview_on_land := true
var guarding := false
var dead := false:
	set(value):
		if dead == value: return
		dead = value
		if dead: _clear_sensor_flash()
		for led in sensor_leds.values(): led.visible = not dead
		last_flags = -1
const CROUCH := "蹲下"
var attack_clip := ""
var attack_time := 0.0
var clock := 0.0
const ShipScale = preload("res://scripts/core/ship_scale.gd")
var world_scale := ShipScale.WORLD
var height_factor := 1.0
var strafe_weight := 0.0
var wrist_until := -1.0

var wrist_barrel := 0
func stop_wrist_fire() -> void:
	if wrist_until < 0: return
	wrist_until = -1.0
	if attack_clip in ["Common_Shoot_A_L","Common_Shoot_A_FA","Common_Shoot_A"]:
		attack_clip = ""
		idle_hold_until = 0
	pose_valid = false

func show_wrist_fire(barrel: int) -> void:
	if actor == null or actor.broken_parts.has("leftArm" if barrel == 0 else "rightArm"): return
	var clip := "Common_Shoot_A_L" if barrel == 0 else "Common_Shoot_A_FA"
	if barrel==1 and not model.animations.has(clip): clip="Common_Shoot_A"
	if model.animations.has(clip) and (clock >= wrist_until or attack_clip != clip): play_attack(clip)
	wrist_barrel = barrel
	wrist_until = clock + 0.15
	pose_valid = false

var model: Dictionary = {}
var paint_overrides: Dictionary = {}
var actor: WarCombatActor
var replica_lead := Vector2.ZERO
var warm_attacks: Array[String] = []
var warm_attack_index := -1
var current_pose: Dictionary = {}
var state_clip := ""
var attack_rate := 1.0

func _ready() -> void:
	if not LobbyClient.paint_changed.is_connected(_paint_changed):
		LobbyClient.paint_changed.connect(_paint_changed)
	if model.is_empty(): model = Catalog.model({"unit": "RGM_79", "kit": "beam_spray"})
	if actor == null: build_model()

const DISTANT_POSE_INTERVAL := 1.0/30.0
const NEAR_POSE_DISTANCE := 500.0
var last_pose_window := -1
var last_pose_stride := 0
var distant_pose_interval:=DISTANT_POSE_INTERVAL
var idle_hold_until := 0.0
var idle_last_aim := Vector2.INF
var idle_last_target := Vector2.INF
const IDLE_DELAY := 1.0
const IDLE_BLEND := 0.25

func reset_idle() -> void:
	idle_hold_until = 0
	idle_last_aim = Vector2.INF
	idle_last_target = Vector2.INF

# Sample a fixed rest pose while aiming. Never hold the last walk stride or
# the extended arm of a throw, and never mutate a shared baked pose.
func _idle_pose() -> Dictionary:
	var rest := pose_for("Common_Idle", 0.0)
	if clock <= idle_hold_until: return rest
	return blend_native(rest, pose_for("Common_Idle", clock), smoothstep(0.0, IDLE_BLEND, clock - idle_hold_until))

const WORK_RECOVERY := 0.14
var last_work_pose: Dictionary = {}
var work_until := 0.0

# An empty machine keeps its driver's paint without granting it input ownership.
func _paint_owner() -> WarCombatActor:
	if actor != null and actor.parked_by >= 0:
		return actor.get_parent().actors[actor.parked_by]
	return actor

func _paint_changed(owner: int, unit: String) -> void:
	if actor == null or _paint_owner().owner_peer != owner or str(actor.config.get("unit", "")) != unit:
		return
	refresh_layer_textures()

func refresh_layer_textures() -> void:
	for layer in sprites:
		var path := str(last_texture_paths.get(layer, ""))
		if not path.is_empty():
			sprites[layer].texture = _layer_texture(str(layer), path)
	_refresh_leds()

func _new_led(key: String) -> SensorLed:
	var led := SensorLed.new()
	led.material = actor.get_parent().sensor_material
	sprites[key].add_child(led)
	sensor_leds[key] = led
	visibility_mask |= VISOR_CLOSED
	led.visible = not dead and not (visibility_flags(VISOR_CLOSED) & VISOR_CLOSED)
	return led

func _bind_light(key: String) -> void:
	var led: SensorLed = sensor_leds.get(key)
	var path: String = last_texture_paths[key]
	var sprite: Sprite2D = sprites[key]
	if led != null and not led.indexed:
		led.bind(sprite,path,last_texture_paths.get(key + "_Close",""))
		return
	if sprite.texture == null: return
	var indices := LedMasks.points(path,Vector2i(sprite.texture.get_size()))
	if led == null:
		if indices.is_empty(): return
		led = _new_led(key)
	led.bind_mask(sprite,path,indices)

func _refresh_leds() -> void:
	if not lights_bound: return
	for key: String in sprites: _bind_light(key)

func _attach_leds() -> void:
	if actor == null or not actor.get_parent() is WarBattleWorld or not LobbyClient.worker_ticket.is_empty(): return
	for prefix in ["","Mortar_"]:
		var key: String = prefix + "Eye"
		if not sprites.has(key):
			key = prefix + "Head"
			if not sprites.has(key) or not sprites.has(key + "_Close"): continue
		_new_led(key)
	lights_bound = true
	_refresh_leds()

func _layer_texture(layer: String, path: String) -> Texture2D:
	if not LobbyClient.worker_ticket.is_empty():
		return null
	if not paint_overrides.is_empty() and paint_overrides.has(PaintRules.part_key(path, layer)):
		return paint_overrides[PaintRules.part_key(path, layer)]
	if paint_overrides.has(path):
		return paint_overrides[path]
	var owner_actor := _paint_owner()
	if owner_actor != null and (owner_actor.is_player or owner_actor.owner_peer > 0):
		var unit := str(actor.config.get("unit", ""))
		var scheme := str(actor.config.get("paint_scheme", "default"))
		var custom: Texture2D = PaintRules.local_texture(unit, path, scheme, layer) if owner_actor.is_player else LobbyClient.paint_texture(owner_actor.owner_peer, unit, layer, path, scheme)
		# A mono-eye rig frequently shares the same head art for both states.
		if custom == null and layer.ends_with("_Close"):
			var open := layer.trim_suffix("_Close")
			if last_texture_paths.get(open, "") == path:
				custom = PaintRules.local_texture(unit, path, scheme, open) if owner_actor.is_player else LobbyClient.paint_texture(owner_actor.owner_peer, unit, open, path, scheme)
		if custom != null:
			return custom
	return preload("res://scripts/rendering/unit_texture_atlas.gd").texture(path)

func _sensor_startup() -> float:
	return SensorFlash.EYE_STARTUP if sprites.has("Eye") else SensorFlash.STARTUP

func attach_pilot_exhaust(vent: Sprite2D) -> void:
	_clear_pilot_exhaust()
	pilot_exhaust = vent
	add_child(vent)
	_sync_pilot_exhaust()

func _clear_pilot_exhaust() -> void:
	if pilot_exhaust == null: return
	pilot_exhaust.hide()
	pilot_exhaust.queue_free()
	pilot_exhaust = null

func _sync_pilot_exhaust() -> void:
	# Use the replicated animation clock so a late snapshot skips elapsed frames.
	var age := attack_time if attack_clip == "EnterPilot" else clock
	var frame := floori((age - SensorFlash.EXHAUST_START) * 10.0)
	if dead or frame >= pilot_exhaust.hframes:
		_clear_pilot_exhaust()
		return
	pilot_exhaust.visible = frame >= 0
	if frame >= 0: pilot_exhaust.frame = frame

func start_sensor_flash(board: bool) -> void:
	_clear_sensor_flash()
	sensor_flash = SensorFlash.new(_sensor_startup() if board and attack_clip == "EnterPilot" else 0.0)
	add_child(sensor_flash)
	update_pose(0.0, true)
	reset_physics_interpolation()

func _clear_sensor_flash() -> void:
	if sensor_flash == null: return
	sensor_flash.hide()
	sensor_flash.queue_free()
	sensor_flash = null

func build_model() -> void:
	warm_attacks.clear()
	warm_attack_index = -1
	height_factor = 1.0
	strafe_weight = 0.0
	wrist_until = -1.0
	_clear_sensor_flash()
	_clear_pilot_exhaust()
	hierarchical = model.unit.skeleton.values().any(func(b): return b.has("parent"))
	battle_rig = Rig.compile_battle(model.unit.skeleton) if hierarchical and actor != null else null
	native_layers = null
	if battle_rig != null:
		native_layers = preload("res://scripts/core/battle_backend.gd").create("WarLayerBatch", "--script-layers")
	rig_rest = battle_rig.rest if battle_rig != null else Rig.worlds(model.unit.skeleton)
	rig_pose = {}
	battle_frame = null
	default_legacy = model.unit.get("rig", {}).get("animationSpace", "legacy-model") != "local"
	mixed_frame = null
	mixed_upper = null
	mixed_lower = null
	submitted_frame = null
	timed_transforms = []
	active_transforms = []
	visibility_mask = SHIELD
	last_flags = -1
	reset_idle()
	last_work_pose = {}
	pose_valid = false
	local_clips.clear()
	locomotion_frames.clear()
	last_locomotion = ""
	advanced_at_tick = -1
	locomotion_clip = null
	locomotion_track = []
	last_sample = null
	last_pose_window = -1
	for saber: EnergySaber in energy_sabers.values(): saber.detach()
	energy_sabers.clear()
	if heat_charge != null:
		heat_charge.hide()
		heat_charge.queue_free()
		heat_charge = null
	# Detach before the pool assigns the old head sprite to another bone.
	for led in sensor_leds.values():
		led.hide()
		led.get_parent().remove_child(led)
		led.queue_free()
	sensor_leds.clear()
	lights_bound = false
	if hammer != null:
		hammer.reset()
		hammer.queue_free()
		hammer = null
	if rotor != null:
		rotor.hide()
		rotor.queue_free()
		rotor = null
	# Reuse a bounded set of layer sprites when a unit redeploys or changes form.
	for index in range(sprite_pool.size()):
		sprite_pool[index].hide();sprite_pool[index].name="PooledLayer_%d"%index
	var used_sprites:=0
	layers.clear();shield_layers.clear();shadow_layers.clear();muzzle_layer_aliases.clear()
	sprites.clear(); layer_specs.clear(); compiled.clear(); render_layers.clear(); draw_lists.clear(); active_layers = []; last_visibility.clear(); last_layer_pose.clear(); last_texture_paths.clear(); last_submit_tick = -1
	active_transforms.clear(); blade_layers.clear(); last_art_key=-1
	blade_sources.clear(); strike_limbs.clear()
	attack_controls_visibility = false
	mounted_variants.clear()
	track_ammo = false
	world_scale = ShipScale.WORLD * ShipScale.rig_factor(model.unit)
	scale = Vector2.ONE * world_scale
	# Layer names are the identity used by pose, visibility and muzzle lookup.
	# Resolve overrides before allocating sprites so a duplicate cannot leave an
	# untracked sprite at the origin. The last drawable definition wins.
	var drawable_layers := {}
	var hammer_sprite: Sprite2D
	for layer in model.unit.layers:
		# Loadout-hidden equipment cannot become visible without build_model().
		# Do not create dormant Sprite2D nodes for the entire armory per actor.
		if layer.get("hidden", false): continue
		# Flame is rendered procedurally by propulsion_effects, including system colors.
		if str(layer.name).contains("Boost"): continue
		# Ground contact is drawn in world space, independent of the facing pose.
		if str(layer.texture).get_file() == "HoverMove_1.png": continue
		var file: String = model.unit.materials.textures.get(layer.texture, "")
		if file.is_empty(): continue
		drawable_layers[layer.name] = layer
	# Some turret rigs export only the artillery condition for both head variants.
	# Keep that condition and bind the extra visor rule on our own layer copy.
	for head in ["Head", "Mortar_Head"]:
		if not drawable_layers.has(head + "_Close"): continue
		if drawable_layers.has(head) and drawable_layers[head + "_Close"].order != drawable_layers[head].order:
			var closed: Dictionary = drawable_layers[head + "_Close"].duplicate()
			closed.order = drawable_layers[head].order
			drawable_layers[head + "_Close"] = closed
		for key in [head, head + "_Close", head.replace("Head", "Eye")]:
			if not drawable_layers.has(key): continue
			var original: Dictionary = drawable_layers[key]
			if original.get("visibleWhen", {}).has("visorClosed"): continue
			var variant := original.duplicate()
			var rules: Dictionary = original.get("visibleWhen", {}).duplicate()
			rules.visorClosed = key == head + "_Close"
			variant.visibleWhen = rules
			drawable_layers[key] = variant
	for layer in drawable_layers.values():
		var file: String = model.unit.materials.textures[layer.texture]
		var sprite:Sprite2D
		if used_sprites<sprite_pool.size():sprite=sprite_pool[used_sprites]
		else:
			sprite=Sprite2D.new();add_child(sprite);sprite_pool.append(sprite)
		used_sprites+=1
		sprite.frame=0;sprite.position=Vector2.ZERO;sprite.rotation=0;sprite.scale=Vector2.ONE;sprite.show()
		sprite.flip_h = layer.get("flipH", false)
		sprite.texture = _layer_texture(str(layer.name), file)
		last_texture_paths[layer.name] = file
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.name = str(layer.name).validate_node_name()
		sprite.use_parent_material = actor != null
		sprite.hframes = int(layer.get("frames", 1))
		sprite.z_index = int(float(layer.order) * 10)
		sprite.modulate = Color(1,1,1,float(layer.get("alpha", 1.0)))
		sprites[layer.name] = sprite
		if layer.get("tetherWeapon", "") == HammerThrow.ID: hammer_sprite = sprite
		layers.append(layer); layer_specs[layer.name] = layer
		var base: Dictionary = rig_rest.get(layer.bone,{})
		var data := LayerTransform.new(base, layer, sprite, battle_rig)
		compiled[layer.name] = data
		# A hidden secondary mount can be queried before its first visible frame.
		if battle_rig != null: sprite.scale = data.scale
		if "Weapon" in str(layer.bone) or "Arm" in str(layer.bone) and layer.get("visibleWhen", {}).has("heldWeapon"):
			blade_layers.append(layer)
		if layer.bone in ["LeftArm", "RightArm", "LeftFoot", "RightFoot"] and not layer.has("shieldHitbox") and layer.get("equipmentOwners", []).is_empty():
			if not strike_limbs.has(layer.bone): strike_limbs[layer.bone] = []
			strike_limbs[layer.bone].append(sprite)
		var conditions: Dictionary = layer.get("visibleWhen", {})
		if conditions.has("heldAttacking"): attack_controls_visibility = true
		for condition in conditions:
			visibility_mask |= int(VISIBILITY_FLAGS.get(condition, 0))
		if conditions.get("shieldVisible", false): shield_layers.append(layer)
		if layer.has("ammoWeapon") or layer.get("visibleWhen", {}).has("ammo_ready"): track_ammo = true
		if not layer.get("hidden",false): render_layers.append(layer)
		else: sprite.hide()
	if hammer_sprite != null:
		for w in model.weapons:
			if w.id == HammerThrow.ID:
				hammer = HammerThrow.new(hammer_sprite, w, sprites)
				add_child(hammer)
				visibility_mask |= HAMMER_OUT
				break
	weapon_art.clear()
	if battle_rig != null:
		for weapon in model.weapons: weapon_art.append(WeaponArt.new(weapon))
	if actor != null: actor.parts.bind(actor)
	update_pose(0.0)
	_attach_leds()
	for layer in render_layers:
		if not layer.get("shadowCaster",true) or layer.has("frameFps") or str(layer.name).contains("Boost"):continue
		var conditions:Dictionary=layer.get("visibleWhen",{})
		if conditions.has("sustainedThrust") or conditions.has("moving"):continue
		var sprite:Sprite2D=sprites[layer.name]
		# A luminous blade must not cast a full-length shadow during ignition.
		if EnergySaber.supports(last_texture_paths[layer.name]): continue
		if sprite.texture==null:continue
		var cell:=sprite.texture.get_size()/Vector2(sprite.hframes,sprite.vframes)
		shadow_layers.append({"sprite":sprite,"texture":sprite.texture,"frame":sprite.frame,"rect":Rect2(-cell/2,cell),"source":Rect2(Vector2(sprite.frame_coords)*cell,cell)})
	native_shadows = native_layers != null and native_layers.has_method("paint_shadows") and not "--script-shadows" in OS.get_cmdline_user_args()
	if native_shadows: native_layers.configure_shadows(shadow_layers)

func _clip_sampler(clip_name: String) -> PoseSampler:
	var sampler: PoseSampler = local_clips.get(clip_name)
	if sampler == null:
		var source := "QuitPilot" if clip_name == CROUCH else clip_name
		var resolved := str(model.unit.get("animationBindings", EMPTY_SPEC).get(source, source))
		var clip: Dictionary = model.unit.get("animationOverrides", EMPTY_SPEC).get(resolved, model.animations.get(resolved, EMPTY_SPEC))
		if clip.is_empty(): return null
		sampler = shared_clips.get(clip)
		if sampler == null:
			# Evict one old entry, never drop the entire roster's decoded clips
			# on a reinforcement or model change. Local samplers stay valid.
			if shared_clips.size() >= 1024:
				shared_clips.erase(shared_clips.keys()[0])
			# Keep editor mutations out of both the interned key and its tracks.
			var snapshot := clip.duplicate(true)
			sampler = PoseSampler.new(snapshot, next_animation_id)
			shared_clips[snapshot] = sampler
			next_animation_id += 1
		local_clips[clip_name] = sampler
	return sampler

func pose_for(clip_name: String, time: float, loop: bool = true) -> Dictionary:
	var sampler: PoseSampler = local_clips.get(clip_name)
	if sampler == null:
		sampler = _clip_sampler(clip_name)
		if sampler == null:
			last_sample = null
			return {}
	var frame := 0
	if not sampler.curves.is_empty() and sampler.duration > 0:
		var t := fmod(time, sampler.duration) if loop else minf(time, sampler.duration)
		frame = roundi(t * 60.0)
	last_sample = _sample(sampler, frame)
	return last_sample.pose

static func _sample(sampler: PoseSampler, frame: int) -> Sample:
	var cache_key := Vector2i(sampler.id, frame)
	var sample: Sample = pose_cache.get(cache_key)
	if sample != null: return sample
	sample = Sample.new(sampler, frame)
	if pose_keys.size() < POSE_CACHE_LIMIT:
		pose_keys.append(cache_key)
	else:
		pose_cache.erase(pose_keys[pose_cursor]); pose_keys[pose_cursor] = cache_key
		pose_cursor = (pose_cursor + 1) % POSE_CACHE_LIMIT
	pose_cache[cache_key] = sample
	return sample

func _baked(sample: Sample) -> Rig.PoseFrame:
	var legacy := default_legacy
	if sample.pose.has("$space"): legacy = sample.pose["$space"] != "local"
	return battle_rig.bake(sample.pose, legacy, sample.get_instance_id(), sample.clip_key, sample.frame)

# Called only during deployment. Sampling must not change the actor's pose,
# attack clock, mount visibility or the last sample used by a live query.
func warm_clip(clip: String, deadline: int, limit := 90) -> bool:
	if battle_rig == null: return true
	var sampler := _clip_sampler(clip)
	if sampler == null: return true
	var cursor: int = battle_rig.warm_frames.get(sampler.id, 0)
	var count := 1 if sampler.curves.is_empty() else clampi(roundi(sampler.duration * 60.0) + 1, 1, limit)
	while cursor < count:
		_baked(_sample(sampler, cursor))
		cursor += 1
		if Time.get_ticks_usec() >= deadline: break
	if battle_rig.warm_frames.size() >= 64 and not battle_rig.warm_frames.has(sampler.id):
		battle_rig.warm_frames.erase(battle_rig.warm_frames.keys()[0])
	battle_rig.warm_frames[sampler.id] = cursor
	return cursor >= count

# Decompress the tracks for this loadout once. Only touch their opening
# samples so that long combos cannot evict the shared locomotion frames.
func warm_loadout(deadline: int) -> bool:
	if battle_rig == null or actor == null or actor.arsenal == null: return true
	if warm_attack_index < 0:
		var clips := {"Common_Daze":true, "Common_Stagger":true}
		for slot in actor.arsenal.simulated_slots:
			var w := actor.weapon_data(slot)
			for key in ["clip", "scopeClip", "reloadClip"]:
				if w.has(key): clips[w[key]] = true
			for stage in w.get("combos", []):
				if stage.has("clip"): clips[stage.clip] = true
			if w.get("symmetricWrist", false):
				clips["Common_Shoot_A_L"] = true
				clips["Common_Shoot_A_FA"] = true
		for name_key in clips:
			if model.animations.has(name_key): warm_attacks.append(name_key)
		warm_attack_index = 0
	while warm_attack_index < warm_attacks.size():
		if Time.get_ticks_usec() >= deadline: return false
		if not warm_clip(warm_attacks[warm_attack_index], deadline, 3): return false
		warm_attack_index += 1
	return true

# Advance authoritative animation time without submitting render transforms.
const PUSH_HOLD := preload("res://scripts/components/melee_interactions.gd").TACKLE_DURATION
const PUSH_RECOVERY := 0.32

# Combo finishers also use Common_Push_A and have their own playback clock.
func is_tackle_pose() -> bool:
	return attack_clip == "Common_Push_A" and actor != null and actor.arsenal != null and not actor.arsenal.melee_active()

func advance_animation(delta: float) -> void:
	if actor != null and not actor.clash.is_empty(): return
	if delta > 0.0: advanced_at_tick = Engine.get_physics_frames()
	if not state_clip.is_empty() and actor != null and actor.stun_remaining <= 0 and state_clip in ["Common_Daze", "Common_Stagger", "Common_Stun"]:
		state_clip = ""; idle_hold_until = 0; pose_valid = false
	if state_clip == "Common_Guard_A_L" and actor != null and actor.arsenal != null and not actor.arsenal.counter_stance:
		state_clip = ""; pose_valid = false
	clock += delta
	if actor != null and not dead:
		if not attack_clip.is_empty() or actor.input_prevents_idle(idle_last_aim, idle_last_target):
			idle_hold_until = clock + IDLE_DELAY
		idle_last_aim = actor.order_aim
		idle_last_target = actor.order_target
	# Fade through neutral instead of snapping the torso at the 45 degree boundary.
	if delta > 0 and actor != null:
		var lean := 0.0
		if moving and (boosting or actor.motor != null and actor.motor.hover) and not dead and actor.stun_remaining <= 0:
			var velocity := actor.velocity
			var lateral := velocity.normalized().dot(Vector2.from_angle(actor.facing).orthogonal())
			lean = signf(lateral) * smoothstep(0.46,0.94,absf(lateral)) * smoothstep(2,35,velocity.length())
		if strafe_weight != lean: strafe_weight = move_toward(strafe_weight,lean,delta*7.5)
	if wrist_until >= 0 and clock >= wrist_until: stop_wrist_fire()
	if not attack_clip.is_empty() and not dead and state_clip.is_empty():
		if is_tackle_pose():
			if actor.tackle_remaining > 0:
				attack_time = minf(PUSH_HOLD, attack_time + delta)
			else:
				# A collision can finish the dash before its nominal duration.
				attack_time = maxf(attack_time, PUSH_HOLD) + delta
				if attack_time >= PUSH_HOLD + PUSH_RECOVERY:
					attack_clip = ""
					idle_hold_until = clock + IDLE_DELAY
			return
		attack_time += delta * attack_rate
		if (attack_clip == "QuitPilot" or attack_clip == CROUCH) and actor != null and actor.emergency_return_remaining >= 0:
			attack_time = minf(attack_time, float(model.animations.get("QuitPilot", {}).get("duration", 0.5)))
		elif (actor == null or actor.arsenal == null or actor.arsenal.combo < 0) and attack_time >= float(model.animations.get(attack_clip,EMPTY_SPEC).get("duration",0.5)): attack_clip = ""

func clash_pose() -> Dictionary:
	return {
	"Body":{"x":0.0,"y":-0.5,"dir":-30.0},"Head":{"x":0.0,"y":-0.5,"dir":0.0},"Eye":{"x":0.0,"y":-0.5,"dir":0.0},
	"Pelvis":{"x":0.0,"y":0.0,"dir":0.0},"RightArm":{"x":-2.0,"y":6.5,"dir":-20.0},"RightShoulder":{"x":-1.5,"y":4.5,"dir":-10.0},
	"RightWeapon":{"x":0.0,"y":0.0,"dir":-20.0},"LeftArm":{"x":1.2,"y":-5.0,"dir":-30.0},"LeftShoulder":{"x":1.2,"y":-5.0,"dir":-30.0},
	"LeftWeapon":{"x":1.2,"y":-5.0,"dir":-30.0},"LeftLeg":{"x":-1.0,"y":-3.0,"dir":-12.0},"LeftFoot":{"x":-1.0,"y":-3.0,"dir":-12.0},
	"RightLeg":{"x":0.0,"y":3.0,"dir":-4.0},"RightFoot":{"x":0.0,"y":3.0,"dir":-4.0}}

# Clash poses use model-space deltas. Rotate the shoulder sockets with the
# chest, then aim the forearm from that socket at the grip, not at the spark.
func _clash_arms(hand: String, axis: float, lean: float, grip: Vector2, shake: float) -> void:
	var body_dir := rad_to_deg(axis) + lean
	var torso := deg_to_rad(body_dir)
	var chest := Vector2(-0.5, 0)
	current_pose.Body = {"x":0.0, "y":chest.x, "dir":body_dir}
	current_pose.Head = {"x":0.0, "y":chest.x, "dir":rad_to_deg(axis)}
	current_pose.Eye = current_pose.Head
	for side in ["Left", "Right"]:
		var bind: Dictionary = rig_rest.get(side + "Arm", {})
		if bind.is_empty(): continue
		var rest := Vector2(bind.get("y", 0), bind.get("x", 0))
		var socket := chest + rest.rotated(torso)
		var shift := socket - rest
		var arm_angle := torso
		if side == hand:
			var mount := "ArmR_WeaponRoot" if side == "Right" else "ArmL_WeaponRoot"
			var wrist: Dictionary = rig_rest.get(mount, {})
			var forward := Vector2(wrist.get("y", 0), wrist.get("x", 0)) - rest if not wrist.is_empty() else Vector2.RIGHT * 12.0
			# The closed fist projects outboard of the straight weapon socket.
			forward.y += 2.5 if side == "Right" else -2.5
			arm_angle = socket.angle_to_point(grip) - forward.angle() + deg_to_rad(shake * .8)
		current_pose[side + "Arm"] = {"x":shift.y, "y":shift.x, "dir":rad_to_deg(arm_angle)}
		current_pose[side + "Shoulder"] = {"x":shift.y, "y":shift.x, "dir":rad_to_deg(torso)}
		if side != hand: current_pose[side + "Weapon"] = current_pose[side + "Arm"]


func _cross_blades(hand: String, shake: float) -> void:
	const Trails = preload("res://scripts/components/blade_trails.gd")
	var state: Dictionary = actor.clash
	var first: bool = state.side > 0
	var other = state.record.b if first else state.record.a
	if not other is WarCombatActor or not is_instance_valid(other) or other.clash.is_empty(): return
	if state.record.get("id") != other.clash.record.get("id"): return
	var w: Dictionary = actor.weapon_data(state.slot)
	var mount := "ArmR_WeaponRoot" if hand == "Right" else "ArmL_WeaponRoot"
	for layer in blade_layers:
		if not Trails.blade_owner(layer, w.id): continue
		var shown: Dictionary = VisualRules.resolve(layer,w.id) if VisualRules.mode(layer) == "mount" else layer
		var bone: String = shown.bone
		if bone != mount and bone != hand + "Weapon": continue
		var data: LayerTransform = compiled[layer.name]
		if data.mounted: data = mounted_variants.get(layer.name,{}).get(true,data)
		if not data.sprite.visible: continue
		var edge = Trails.heat_edge(w,shown.texture)
		var axe := str(shown.texture).ends_with("ZN_HeatHawk.png")
		var saber = energy_sabers.get(layer.name)
		var strike: Vector2
		var handle: Vector2
		if saber != null and saber.profile.is_empty() and saber.reverse_strip == null:
			strike = Vector2(0, saber.grip.x - 8.0)
			handle = Vector2(0, saber.grip.x + 2.0)
		elif axe:
			# Painted edge and centre of the haft on the 20x27 Heat Hawk.
			strike = Vector2(-1.5, -4.0)
			handle = Vector2(-5.5, 9.0)
		elif edge != null and edge.size() >= 4:
			strike = Vector2(edge[0],edge[1]).lerp(Vector2(edge[2],edge[3]),0.89)
			handle = Vector2(edge[2],edge[3]) + Vector2(0, 4)
		elif "Heat" in w.id:
			var spec: Dictionary = actor.get_parent().blade_trails.bounds(data.sprite)
			if spec.is_empty(): continue
			strike = spec.a.lerp(spec.b,0.6)
			handle = spec.b
		else: continue
		var center: Vector2 = (actor.position + other.position) * 0.5
		var contact := to_local(center + Vector2.UP * (actor.elevation+other.elevation)*0.5)
		var axis: float = angle_difference(rotation, actor.position.angle_to_point(other.position))
		var angle := -71.0 if first else 43.0
		var lean := -30.0 if first else -58.0
		if axe:
			# The bright bevel is on the negative X side of the source image.
			angle = -61.0 if first else -7.0
			lean = -17.0 if first else 32.0
		var turn := axis + deg_to_rad(angle + 1.4*shake) - data.rotation
		if data.scale.y < 0: turn += PI
		var sprite_angle := turn + PI/2 + data.rotation
		var pivot := contact - data.offset.rotated(turn) - (strike*data.scale).rotated(sprite_angle)
		var grip := contact + ((handle-strike)*data.scale).rotated(sprite_angle)
		_clash_arms(hand, axis, lean, grip, shake)
		current_pose[bone] = {"x":pivot.y-data.x+data.height,"y":pivot.x-data.y,"dir":rad_to_deg(turn)-data.direction}
		return

func _locomotion(clip: String) -> void:
	if clip != last_locomotion:
		last_locomotion = clip
		locomotion_clip = _clip_sampler(clip)
		locomotion_track = locomotion_frames.get_or_add(clip, [])
	if locomotion_clip == null:
		last_sample = null
		current_pose = {}
		return
	var index := 0
	if not locomotion_clip.curves.is_empty() and locomotion_clip.duration > 0:
		index = roundi(fmod(clock,locomotion_clip.duration) * 60.0)
	if index < 0 or index >= 120:
		current_pose = pose_for(clip,clock)
		return
	if index >= locomotion_track.size(): locomotion_track.resize(120)
	var frame: Rig.PoseFrame = locomotion_track[index]
	if frame == null:
		last_sample = _sample(locomotion_clip, index)
		frame = _baked(last_sample)
		locomotion_track[index] = frame
	current_pose = frame.pose
	battle_frame = frame

func submit_work_pose():
	# Update on the physics clock for interpolation at higher display rates.
	update_pose(0)
	last_submit_tick = Engine.get_physics_frames()

func _work_animation() -> bool:
	if dead or actor.stun_remaining>0 or not state_clip.is_empty() or not attack_clip.is_empty() or not actor.clash.is_empty() or actor.cargo!=null or guarding or actor.arsenal.switch_remaining>0:
		last_work_pose = {}
		return false
	var locomotion := "Common_Idle"
	if moving or boosting:
		locomotion = "OnMoving" if boosting or actor.in_space or actor.abilities.flying or actor.parts.boost_pose else "OnMovingWalk"
	if actor.tool_motion>=0:
		# The stroke owns the upper body. A running idle or walk track adds
		# its own arm swing and makes identical strikes land differently.
		var rest := pose_for("Common_Idle",0.0)
		current_pose = preload("res://scripts/components/field_engineering.gd").work_pose(rest,actor.tool_motion)
		if moving or boosting:
			var legs := pose_for(locomotion,clock)
			for bone in Rig.BattleRig.LEGS: current_pose[bone] = legs.get(bone,EMPTY_SPEC)
		last_work_pose = current_pose
		work_until = clock+WORK_RECOVERY
		idle_hold_until = clock + IDLE_DELAY
		return true
	if clock>=work_until:
		last_work_pose = {}
		return false
	current_pose = blend_native(pose_for(locomotion,0.0 if locomotion == "Common_Idle" else clock),last_work_pose,smoothstep(0,WORK_RECOVERY,work_until-clock),false,true)
	return true

# Raise into the last frame before the slash. A short tap finishes the
# same lift using combo_age, so the arm never jumps back to the idle pose.
func _raising_saber(clip: String) -> bool:
	var arsenal := actor.arsenal
	var stage: Dictionary
	var elapsed: float
	if arsenal.melee_active():
		stage = arsenal.current_stage()
		if not stage.has("chargeReleaseTime") or arsenal.combo_age >= stage.chargeReleaseTime: return false
		elapsed = arsenal.combo_age
	elif weapon_slot >= 0 and (arsenal.charge_slot == weapon_slot or arsenal.secondary_charge_slot == weapon_slot):
		var plan = arsenal.plans[weapon_slot]
		if plan.charge_stage.is_empty(): return false
		stage = plan.charge_stage
		elapsed = arsenal.charge if arsenal.charge_slot == weapon_slot else arsenal.secondary_charge
	else: return false
	var weight := smoothstep(0.0,maxf(0.001,stage.chargeReleaseTime),elapsed)
	var held := pose_for(stage.clip,stage.sourceWindup,false)
	var moving_legs := moving or boosting or clip.begins_with("OnMoving")
	if weight >= 1.0 and not moving_legs:
		current_pose = held
	else:
		var base := pose_for(clip,clock if moving_legs else 0.0)
		current_pose = blend_native(base,held,weight,false,moving_legs)
	idle_hold_until = clock + IDLE_DELAY
	pose_valid = false
	return true

func update_pose(delta: float, apply_sprites: bool = true, after_tick := false) -> void:
	if delta != 0 or not state_clip.is_empty() or wrist_until >= 0 or (not after_tick and not attack_clip.is_empty()):
		advance_animation(delta)
	if actor != null and (actor.tool_motion >= 0 or not last_work_pose.is_empty()):
		if _work_animation():
			pose_valid = false
			if apply_sprites: apply_pose()
			return
	if actor != null and not actor.clash.is_empty():
		var custom: Dictionary = pose_for("Melee_Clash", float(actor.clash.record.elapsed))
		# Never write the tremor into a shared baked animation sample.
		current_pose = custom.duplicate() if not custom.is_empty() else clash_pose()
		var age := float(actor.clash.record.elapsed)
		var shake := (sin(age*47.0) + 0.42*sin(age*69.0)) * float(actor.clash.side)
		var parts: Array = actor.weapon_data(int(actor.clash.slot)).get("requiredParts", [])
		var side := "Left" if "leftArm" in parts and "rightArm" not in parts else "Right"
		for suffix in ["Arm", "Weapon", "Shoulder"]:
			var bone: String = side + suffix
			if not current_pose.has(bone): continue
			var channel: Dictionary = current_pose[bone].duplicate()
			var amplitude := shake * (0.4 if suffix == "Shoulder" else 1.0)
			channel.y = float(channel.get("y", 0)) + 0.52*amplitude
			channel.dir = float(channel.get("dir", 0)) + 1.4*amplitude
			current_pose[bone] = channel
		if custom.is_empty(): _cross_blades(side,shake)
		if apply_sprites: apply_pose()
		return
	# Both properties filter out passengers. Cache their resolved values for
	# the whole sample so blending, locomotion and the state key agree.
	var moving_now := moving
	var boosting_now := boosting
	var clip := "Common_Idle"
	var airborne := actor != null and actor.sfs_unit.is_empty() and (actor.in_space or actor.elevation > 2 or actor.abilities.flying or actor.parts.boost_pose)
	var hover: bool = actor != null and actor.motor != null and actor.motor.hover and not actor.submerged and not actor.in_space
	if guarding:
		clip = "Guard"
	elif boosting_now or moving_now and hover or airborne:
		clip = "OnMovingReversing" if actor != null and actor.velocity.dot(Vector2.from_angle(actor.facing)) < -1 and model.animations.has("OnMovingReversing") else "OnMoving"
	elif moving_now:
		clip = "OnMovingWalk"
	if actor != null and actor.parked_by >= 0 and model.animations.has("NoPilotIdle"):
		clip = "NoPilotIdle"
	if not state_clip.is_empty(): clip = state_clip
	if actor != null and actor.cargo != null and not dead:
		# A carried device replaces the hands, not locomotion. Stop residual
		# network velocity from restarting a walk while planting or picking up.
		if state_clip.is_empty() and actor.cargo.busy():
			clip = "Common_Idle"
		var base := _idle_pose() if clip == "Common_Idle" and not actor.cargo.busy() else pose_for(clip,0.0 if clip == "Common_Idle" else clock,state_clip.is_empty())
		current_pose = actor.cargo.carry_pose(base)
		pose_valid = false
		if apply_sprites:
			apply_pose()
			actor.cargo.sync_grip(self)
		return
	if attack_clip == "Common_Push_A" and is_tackle_pose() and not dead and state_clip.is_empty():
		# Keep the pelvis, feet, shield and torso on one clock, even when the
		# motor is still coasting. Blend directly into the next locomotion pose.
		var push := pose_for(attack_clip, 0.0, false)
		var weight := smoothstep(0.0, 0.085, attack_time) * (1.0 - smoothstep(PUSH_HOLD, PUSH_HOLD + PUSH_RECOVERY, attack_time))
		current_pose = push if weight >= 1.0 else blend_native(pose_for(clip, 0.0 if clip == "Common_Idle" else clock), push, weight)
		pose_valid = false
		if apply_sprites: apply_pose()
		return
	if dead:
		clip = "Common_Dead"
	# A combat pose can be queried by the muzzle, the trail and the draw
	# pass. Resolve the action state once per query, including network swaps.
	var weapons := actor.arsenal if actor != null else null
	var melee := weapons != null and weapons.combo >= 0
	var reload_time := 0.0
	var simple_attack := false
	# A straight boost is just another baked locomotion clip. Only lateral
	# travel with an authored side pose requires an extra locomotion blend.
	var strafe := ""
	if moving_now and (boosting_now or hover) and not is_zero_approx(strafe_weight):
		var side := "right" if strafe_weight > 0 else "left"
		if model.unit.get("godotMotion", EMPTY_SPEC).has(side): strafe = side
	var overlay := (moving_now and guarding) or not strafe.is_empty()
	if weapons != null:
		if not dead and not guarding and state_clip.is_empty() and actor.stun_remaining <= 0 and actor.abilities.evasion <= 0 \
				and (weapons.charge_slot >= 0 or weapons.secondary_charge_slot >= 0 or melee) and _raising_saber(clip):
			if apply_sprites: apply_pose()
			return
		# A held beam outlives the fire input. Fixed emitters like the Zock
		# have no attack clip, so keep idle suppressed even on a muzzle probe.
		if is_finite(weapons.stream_heading):
			idle_hold_until = clock + IDLE_DELAY
		if actor.slot < weapons.reloads.size(): reload_time = weapons.reloads[actor.slot]
		# Unmodified locomotion needs just a clip and clock. In particular a
		# post-action hold needs neither a new idle sample nor a full state hash.
		if battle_rig != null and attack_clip.is_empty() and state_clip.is_empty() and not dead \
				and not actor.order_scoped and not overlay \
				and reload_time <= 0 and weapons.switch_remaining <= 0 and weapons.artillery_slot < 0 \
				and actor.abilities.active.is_empty() and actor.turret_angles.is_empty():
			pose_valid = false
			var active := clip != "Common_Idle" or actor.abilities.evasion > 0 or actor.reload_remaining > 0 or melee
			if not active and idle_hold_until > 0 and clock < idle_hold_until + IDLE_BLEND:
				current_pose = _idle_pose()
			else:
				_locomotion(clip)
				if active: idle_hold_until = clock + IDLE_DELAY
			if apply_sprites: apply_pose()
			return
		# Draw and fire queries can use the attack sample directly when no
		# reload, system, turret or strafe overlay will modify it.
		simple_attack = battle_rig != null and not attack_clip.is_empty() and not dead and state_clip.is_empty() \
				and reload_time <= 0 and not overlay \
				and weapons.artillery_slot < 0 and actor.abilities.active.is_empty() and actor.turret_angles.is_empty()
		# A normal draw is the final user of this pose on a physics tick.
		# Only a muzzle or shield probe needs to publish a reusable state key.
		if simple_attack or (apply_sprites and (not pose_valid or evaluated_at != clock)):
			pose_valid = false
		else:
			var key := hash([clock, attack_time, attack_clip, state_clip, weapon_slot, actor.order_scoped, moving_now, boosting_now, guarding, dead, airborne, actor.elevation, actor.velocity, actor.facing, weapons.combo_age, reload_time, weapons.switch_remaining, actor.abilities.age, actor.abilities.active.get("id", ""), actor.stun_remaining, weapons.counter_stance, weapons.combo, hash(actor.turret_angles), weapons.artillery_slot, weapons.artillery_age])
			if pose_valid and evaluated_pose_key == key:
				if apply_sprites: apply_pose()
				return
			evaluated_at = clock; evaluated_pose_key = key; pose_valid = true
	# An attack replaces the base and scoped pose completely.
	var attacking := not attack_clip.is_empty() and not dead and state_clip.is_empty()
	var pose:Dictionary
	if not attacking:
		var hold_rest := clip == "Common_Idle" and weapons != null and (actor.order_scoped or reload_time > 0 or weapons.switch_remaining > 0)
		pose = pose_for(clip, 0.0 if hold_rest else clock, not dead and state_clip.is_empty())
	if not attacking and actor != null and actor.order_scoped and not dead and state_clip.is_empty() and not guarding:
		var held: Dictionary = actor.weapon_data()
		var hold_clip := str(held.get("scopeClip", held.get("clip", "")))
		var holding := pose_for(hold_clip, float(held.get("scopePoseTime", 0)), false)
		if not holding.is_empty(): pose = blend_native(pose, holding, 1, false, true)
	if attacking:
		if melee:
			var stage: Dictionary = weapons.current_stage()
			var age: float = weapons.combo_age
			var swing_start := float(stage.get("chargeReleaseTime",stage.get("hitStart",0.2)))
			var windup := float(stage.get("sourceWindup", swing_start))
			if age < swing_start:
				attack_time = windup * age / maxf(0.001, swing_start)
			else:
				var tail_age := maxf(0.0, age - float(stage.get("hitEnd", 0.44)))
				var elapsed := age - swing_start + tail_age * (float(stage.get("returnRate", 1.0)) - 1.0)
				attack_time = windup + elapsed * float(stage.get("playbackRate", 1))
		pose = pose_for(attack_clip, attack_time, false)
		if moving_now and not (actor != null and (actor.tackle_remaining > 0 or melee)):
			var upper := last_sample
			var legs := pose_for("OnMoving" if boosting_now or hover or airborne else "OnMovingWalk", clock)
			if simple_attack and upper != null and last_sample != null:
				if upper != mixed_upper or last_sample != mixed_lower:
					mixed_upper = upper
					mixed_lower = last_sample
					mixed_frame = battle_rig.moving_attack(_baked(upper), _baked(last_sample))
				if mixed_frame != null:
					pose = mixed_frame.pose
					battle_frame = mixed_frame
			if not simple_attack or upper == null or last_sample == null or mixed_frame == null:
				pose = pose.duplicate()
				for bone in Rig.BattleRig.LEGS:
					pose[bone] = legs.get(bone, EMPTY_SPEC)
		# The melee controller owns the end of a swing. Only ranged clips
		# use the animation's duration and the weapon's return blend.
		if not melee and ((attack_clip != "QuitPilot" and attack_clip != CROUCH) or actor == null or actor.emergency_return_remaining < 0):
			var remaining := float(model.animations.get(attack_clip, EMPTY_SPEC).get("duration", 0.5)) - attack_time
			if remaining <= 0.0:
				attack_clip = ""
			elif weapons != null and actor.slot >= 0 and not actor.order_scoped and weapons.jobs.is_empty():
				# Many RTS shooting clips end on a held pose. Ease only the tail
				# back to locomotion, leaving the windup and barrel samples intact.
				var gun: Dictionary = actor.weapon_data()
				if gun.get("clip") != attack_clip and actor.secondary_slot >= 0:
					gun = actor.weapon_data(actor.secondary_slot)
				var fade := float(gun.get("tuning", EMPTY_SPEC).get("returnTime", 0.0))
				if remaining < fade and gun.get("clip") == attack_clip and gun.get("type") != "melee":
					var base := pose_for(clip, 0.0 if clip == "Common_Idle" else clock)
					pose = blend_native(base, pose, smoothstep(0.0, fade, remaining), false, moving_now)
		if simple_attack and not attack_clip.is_empty():
			current_pose = pose
			idle_hold_until = clock + IDLE_DELAY
			if apply_sprites: apply_pose()
			return
	if weapons != null and not dead and actor.stun_remaining <= 0:
		var native: Dictionary = model.unit.get("godotMotion", EMPTY_SPEC)
		if moving_now and guarding:
			pose = pose.duplicate()
			var legs := pose_for("OnMoving" if boosting_now or hover or airborne else "OnMovingWalk", clock)
			for bone in ["Pelvis", "LeftFoot", "RightFoot", "LeftLeg", "RightLeg"]: pose[bone] = legs.get(bone, EMPTY_SPEC)
		if not strafe.is_empty():
			# Directional movement may shift the legs, never add yaw to the torso or weapon.
			pose = blend_native(pose, native[strafe], absf(strafe_weight), true)
		if reload_time > 0 and native.has("reload"):
			var total := float(actor.weapon_data().tuning.get("reload", 1))
			var sample := native_sample(native.reload,1 - reload_time / maxf(0.01,total))
			pose = blend_native(pose, sample, 1, false, true)
		elif weapons.switch_remaining > 0 and actor.weapon_data().get("switchAnimation", true) and attack_clip.is_empty():
			var total := float(actor.weapon_data().tuning.get("switchTime", 0.2))
			pose = switch_pose(pose, 1 - weapons.switch_remaining / maxf(0.01, total))
	if reload_time > 0 and actor.stun_remaining <= 0 and not dead:
		var reload_clip := str(actor.weapon_data().get("reloadClip",""))
		if not reload_clip.is_empty() and model.animations.has(reload_clip):
			var progress:float = 1.0-reload_time/maxf(0.01,float(actor.weapon_data().tuning.get("reload",1)))
			pose=blend_native(pose,pose_for(reload_clip,progress*float(model.animations[reload_clip].duration),false),1,false,true)
	if actor != null and actor.abilities != null and not actor.abilities.active.is_empty() and actor.abilities.active.type != "ejection" and not dead and actor.stun_remaining <= 0 and not weapons.attacking() and not guarding:
		var system_clip: Dictionary = model.animations.get("Common_System_A",{})
		if actor.abilities.age < float(system_clip.get("duration",0)): pose = pose_for("Common_System_A",actor.abilities.age,false)
	if weapons != null and weapons.artillery_slot >= 0 and not dead and actor.stun_remaining <= 0:
		var mortar_weapon: Dictionary = actor.weapon_data(weapons.artillery_slot)
		var age: float = weapons.artillery_age
		var stage: Dictionary = {"time": 0.0, "clip": mortar_weapon.get("clip", "Common_Idle")}
		for item in mortar_weapon.mortar.get("animations", []):
			if float(item.time) <= age: stage = item
		pose = pose_for(str(stage.clip), maxf(0, age - float(stage.time)), false)
	var performing: bool = clip != "Common_Idle" or not attack_clip.is_empty()
	if actor != null:
		performing = performing or actor.order_scoped or actor.abilities.evasion > 0 or actor.reload_remaining > 0 or weapons.switch_remaining > 0 or weapons.artillery_slot >= 0 or melee
		performing = performing or (not actor.abilities.active.is_empty() and actor.abilities.age < float(model.animations.get("Common_System_A", EMPTY_SPEC).get("duration", 0)))
	if dead:
		idle_hold_until = 0
	elif performing:
		idle_hold_until = clock + IDLE_DELAY
	elif idle_hold_until > 0 and clock < idle_hold_until + IDLE_BLEND:
		pose = _idle_pose()
	if model.unit.get("animationBindings", EMPTY_SPEC).has(clip) and attack_clip.is_empty() and (not state_clip.is_empty() or idle_hold_until <= 0 or clock >= idle_hold_until + IDLE_BLEND):
		pose = pose_for(clip, clock, not dead and state_clip.is_empty())
	current_pose = pose
	if actor != null and not actor.turret_angles.is_empty() and weapons.artillery_slot < 0:
		pose = pose.duplicate()
		for bone in actor.turret_angles:
			pose[bone] = {"dir": rad_to_deg(actor.turret_angles[bone]) - float(model.unit.skeleton.get(bone, {}).get("endDirOffset", 0))}
		current_pose = pose
	if not apply_sprites: return
	apply_pose()

# Physics ticks between presentation samples only. Gameplay queries still sample
# the current simulation clock, even between two visible frames.
static func crowd_stride(count: int, zoom: float, distance_sq: float, hz: int) -> int:
	if count < 48: return 1
	# Zooming in restores detail. At tactical zoom the same silhouette is
	# only a few dozen pixels high. Keep the centre of the view smoother.
	var rate := 20 if count < 96 else 15 if count < 180 else 12 if count < 400 else 10 if count < 800 else 8
	if zoom >= 0.75: rate = maxi(rate, 20)
	elif zoom >= 0.5: rate = maxi(rate, 12)
	if distance_sq * zoom * zoom < 210.0 * 210.0: rate = maxi(rate, 20)
	return maxi(1, roundi(float(hz) / rate))

func _display_stride(world) -> int:
	if distant_pose_interval <= 0.0 or actor.is_player or actor.viewer_locked or world.camera == null: return 1
	if world is WarBattleWorld and (world.camera_target == actor or world.player == actor): return 1
	if not actor.clash.is_empty() or actor.arsenal.combo >= 0 or actor.tackle_remaining > 0 or actor.abilities.evasion > 0: return 1
	if dead or not state_clip.is_empty() or actor.cargo != null or actor.tool_motion >= 0: return 1
	var count: int = world.presented_count if world is WarBattleWorld else 0
	var distance_sq := actor.position.distance_squared_to(world.camera.position)
	var zoom: float = world.camera.zoom.x
	var radius := 260.0 if count >= 40 else NEAR_POSE_DISTANCE
	if zoom >= 0.7 and distance_sq <= radius * radius: return 1
	var hz := Engine.physics_ticks_per_second
	var interval := distant_pose_interval
	if count >= 40 and distance_sq > 850.0 * 850.0: interval = maxf(interval, 1.0 / 20.0)
	return maxi(roundi(interval * hz), crowd_stride(count, zoom, distance_sq, hz) if adaptive_poses else 1)

var adaptive_poses := true
var last_display_slot := -1
var last_display_shield := false
var last_display_guard := false
var last_attack_state := false

func _process(_delta: float) -> void:
	var tick := Engine.get_physics_frames()
	if last_submit_tick == tick or actor == null or not actor.presentation_active or not is_visible_in_tree(): return
	var world := actor.get_parent()
	var stride := _display_stride(world)
	# Draw important visibility edges immediately, then resume the usual phase.
	if last_display_slot != weapon_slot or last_display_shield != shield_visible or last_display_guard != guarding \
			or last_parts != actor.broken_parts or (attack_controls_visibility and last_attack_state != held_attacking()):
		last_attack_state = held_attacking()
		last_display_slot = weapon_slot
		last_display_shield = shield_visible
		last_display_guard = guarding
		last_pose_window = -1
	# Stagger submissions. Invalidate the window on tier changes.
	if stride > 1:
		var phase := tick
		if adaptive_poses and stride >= 4 and world is WarBattleWorld and world._last_draw_tick == tick:
			phase = world.pose_phase
		@warning_ignore("integer_division")
		var window := (phase + actor.actor_id % stride) / stride
		if window == last_pose_window and stride == last_pose_stride:
			# No further evaluation until the simulation advances.
			last_submit_tick = tick
			return
		last_pose_window = window
		last_pose_stride = stride
	else:
		last_pose_window = -1
	update_pose(0, true, advanced_at_tick == tick)
	last_submit_tick = tick

func _resolve_layers(weapon: Dictionary, attacking: bool) -> DrawList:
	var list := DrawList.new()
	var overrides: Dictionary = weapon.get("attackTextures", {}) if attacking else {}
	for layer in render_layers:
		var data: LayerTransform = compiled[layer.name]
		var sprite := data.sprite
		if not layer_visible(layer, last_visibility):
			list.hidden.append(sprite)
			continue
		var shown: Dictionary = layer
		if data.mounted:
			shown = VisualRules.resolve(layer, str(weapon.id))
			if battle_rig != null:
				var held := VisualRules.held(layer.weaponVisual, str(weapon.id))
				var variants: Dictionary = mounted_variants.get_or_add(layer.name, {})
				if not variants.has(held):
					variants[held] = LayerTransform.new(rig_rest.get(shown.bone, {}), shown, sprite, battle_rig)
				data = variants[held]
		var key: String = overrides.get(layer.name, shown.texture)
		if not shield_visible and layer.has("damagedTexture"): key = layer.damagedTexture
		list.layers.append(layer)
		list.bindings.append(data)
		list.orders.append(int(float(shown.get("order", 0))*10))
		list.paths.append(model.unit.materials.textures.get(key, ""))
		if battle_rig == null: continue
		var timed := not data.mounted and (data.animated or data.movement_only)
		if timed: list.timed.append(data)
		if native_layers == null or not timed: list.active.append(data)
		if native_layers != null and not timed:
			if data.batch_slot < 0:
				data.batch_slot = native_layers.register_layer(sprite, data.index,
					data.x, data.y, data.height, data.direction, data.rotation, data.offset)
			list.slots.append(data.batch_slot)
	return list

func _bind_layers(list: DrawList) -> void:
	active_layers = list.layers
	active_transforms = list.active
	timed_transforms = list.timed
	for sprite in list.hidden:
		if sprite.visible: sprite.hide()
	for i in list.bindings.size():
		var data := list.bindings[i]
		var sprite := data.sprite
		if not sprite.visible:
			sprite.show()
			revealed_layers.append(sprite)
		var id: String = active_layers[i].name
		var path := list.paths[i]
		if not path.is_empty() and last_texture_paths.get(id, "") != path:
			sprite.texture = _layer_texture(id, path)
			last_texture_paths[id] = path
			if lights_bound:
				_bind_light(id)
				if id.ends_with("Head_Close") and sprites.has(id.trim_suffix("_Close")):
					_bind_light(id.trim_suffix("_Close"))
		if battle_rig == null: continue
		if data.mounted:
			data.last_x = INF
			compiled[id] = data
		if sprite.scale != data.scale: sprite.scale = data.scale
		if sprite.z_index != list.orders[i]: sprite.z_index = list.orders[i]
		if not data.mounted and not data.animated and not data.movement_only and sprite.frame != data.frame:
			sprite.frame = data.frame
	if native_layers != null: native_layers.configure(list.slots)

func apply_pose() -> void:
	ensure_rig_pose()
	rig_batch_active = true
	var index:=clampi(weapon_slot,0,model.weapons.size()-1)
	var carrying := actor != null and actor.cargo != null
	var active_weapon:Dictionary=EMPTY_HANDS if carrying else model.weapons[index]
	var attacking := not carrying and held_attacking()
	# Most clips change only the bone frame. Avoid resolving and rebinding
	# every sprite at fire start/end unless the weapon uses alternate art.
	var display:int
	var uses_attack_art:bool
	if carrying:
		display = -1
		uses_attack_art = false
	elif index < weapon_art.size() and wrist_until < 0.0 and (actor.arsenal == null or actor.arsenal.combo < 0):
		var art:=weapon_art[index]
		uses_attack_art=attack_controls_visibility or art.uses_attack
		display=art.attack if attacking else art.ready
	else:
		uses_attack_art=attack_controls_visibility or active_weapon.has("attackTextures")
		display=display_index(active_weapon, attacking)
	var art_key := weapon_slot * 2 + int(attacking and uses_attack_art)
	if carrying: art_key = -100
	var flags := visibility_flags(visibility_mask)
	# The wrist changes the arm variant, independently of the held weapon.
	if clock < wrist_until and not dead:
		flags |= LEFT_WRIST if wrist_barrel == 0 else RIGHT_WRIST
	var initial_flags := last_flags < 0
	var visor_changed := not initial_flags and ((flags ^ last_flags) & VISOR_CLOSED) != 0
	# Only construct the full rule dictionary when a layer's inputs change.
	var visibility_changed: bool = flags != last_flags or art_key != last_art_key or last_display != display \
		or (battle_rig == null and (last_visibility.heldWeapon != active_weapon.id or last_visibility.kit != model.kit)) \
		or (actor != null and last_parts != actor.broken_parts) or (track_ammo and ammo_visibility_changed())
	if visibility_changed:
		# Damage, respawn and changes made by the editor invalidate the complete
		# variant set. Magazine-driven layers need live ammo checks as before.
		if last_flags < 0 or actor != null and last_parts != actor.broken_parts or last_visibility.get("kit") != model.kit:
			draw_lists.clear()
			if actor != null: last_parts = actor.broken_parts.duplicate()
		last_art_key = art_key
		last_display = display
		last_flags = flags
		last_visibility = make_visibility(active_weapon, attacking, display, flags, track_ammo)
		var key := Vector3i(art_key, flags, display)
		var cacheable := battle_rig != null and not track_ammo
		var list: DrawList = draw_lists.get(key) if cacheable else null
		if list == null:
			list = _resolve_layers(active_weapon, attacking)
			if cacheable:
				if draw_lists.size() >= 24: draw_lists.clear()
				draw_lists[key] = list
		_bind_layers(list)
	elif not uses_attack_art and last_visibility.heldAttacking != attacking:
		last_visibility.heldAttacking = attacking
	if battle_rig != null:
		var values := battle_frame.values
		# A held pose can still have animated tracks (treads, rotors).
		var unchanged: bool = not visibility_changed and submitted_frame == battle_frame
		if native_layers != null and not unchanged:
			native_layers.submit(battle_frame.get_instance_id(), values, submitted_frame == null)
		var submissions := timed_transforms if unchanged or native_layers != null else active_transforms
		if not submissions.is_empty():
			var walking := moving and not dead and not actor.in_space and not actor.abilities.flying and not actor.parts.boost_pose
			for data in submissions:
				data.submit(values, clock, walking)
		submitted_frame = battle_frame
	else:
		for layer in active_layers:
			var data: LayerTransform = compiled[layer.name]
			if data.mounted: apply_mounted_transform(VisualRules.resolve(layer, str(active_weapon.id)), data.sprite)
			else: apply_layer_transform(layer, data.sprite)
	rig_batch_active = false
	# Hidden layers skip pose submissions. Initialize interpolation only AFTER
	# both rig paths have assigned their current position and rotation.
	if not revealed_layers.is_empty():
		for sprite in revealed_layers:
			sprite.reset_physics_interpolation()
		revealed_layers.clear()
	if visor_changed or initial_flags:
		for led in sensor_leds.values(): led.visible = not dead and not (flags & VISOR_CLOSED)
	if pilot_exhaust != null: _sync_pilot_exhaust()
	if sensor_flash != null:
		var age := attack_time if attack_clip in ["QuitPilot", "EnterPilot"] else clock
		if not sensor_flash.sample_pose(self, age): _clear_sensor_flash()
	if hammer != null:
		hammer.sample(attack_clip == HammerThrow.CLIP and active_weapon.id == HammerThrow.ID and not dead and state_clip.is_empty() and (actor == null or actor.stun_remaining <= 0), attack_time)
	if rotor != null and rotor.visible:
		rotor.sample(clock, dead or actor.hp <= 0 or actor.silhouette)
	if actor != null and visibility_changed:
		_sync_sabers(active_weapon.get("type") == "melee")
	var heat_weapon := active_weapon.has("heatEdge") and active_weapon.has("meleeCharge")
	if heat_charge != null and not heat_weapon: heat_charge.hide()
	if actor != null and (heat_weapon or not energy_sabers.is_empty()):
		var swinging := actor.arsenal.melee_active()
		var charge_fx := Vector2(0,-1)
		if active_weapon.has("meleeCharge") and not swinging:
			var seconds := maxf(0.001,active_weapon.chargeSeconds)
			var elapsed := 0.0
			if index == actor.arsenal.charge_slot: elapsed = actor.arsenal.charge
			elif index == actor.arsenal.secondary_charge_slot: elapsed = actor.arsenal.secondary_charge
			charge_fx = Vector2(minf(1.0,elapsed/seconds),elapsed-seconds)
		if swinging:
			var stage: Dictionary = actor.arsenal.current_stage()
			var age: float = actor.arsenal.combo_age
			swinging = age >= float(stage.get("hitStart", 0.2)) - 0.10 and age < float(stage.get("hitEnd", 0.4)) + 0.06
			if stage.get("chargedMelee",false):
				charge_fx = Vector2(1.0-smoothstep(stage.hitEnd,stage.hitEnd+0.18,age),0.5+age)
		if heat_weapon:
			_update_heat_charge(active_weapon,charge_fx)
		for key in energy_sabers:
			energy_sabers[key].sample(clock, swinging, dead or actor.stun_remaining > 0.0,charge_fx)

func _update_heat_charge(weapon: Dictionary, state: Vector2) -> void:
	if state.x <= 0.0 or dead or actor.stun_remaining > 0.0:
		if heat_charge != null: heat_charge.hide()
		return
	for layer in blade_layers:
		if weapon.id not in layer.get("equipmentOwners",[]): continue
		var source: Sprite2D = sprites[layer.name]
		if not source.visible: continue
		var edge: Array = weapon.heatEdge
		if heat_charge == null:
			heat_charge = ChargeAura.new()
			source.add_child(heat_charge)
			heat_charge.tint_edge(Color(edge[4]) if edge.size()>4 else Color("ff9128"))
			var start := Vector2(edge[2],edge[3])
			var end := Vector2(edge[0],edge[1])
			for i in 11: heat_charge.spine.append(start.lerp(end,i/10.0))
		elif heat_charge.get_parent() != source:
			heat_charge.reparent(source,false)
		heat_charge.show()
		heat_charge.update_charge(heat_charge.spine,clock,state)
		return
	if heat_charge != null: heat_charge.hide()

const LANCER_POSES := ["EF_BeamLancer_ModeA.png", "EF_BeamLancer_ModeB.png"]

func _sync_sabers(drawn: bool) -> void:
	# The second swing turns the same fork sideways. Keep both blades lit.
	var lance_age := 0.0
	if not energy_sabers.is_empty():
		for key in energy_sabers.keys():
			var saber: EnergySaber = energy_sabers[key]
			if drawn and saber.source_path == last_texture_paths[key] and EnergySaber.deployed(saber.source_path, saber.sprite): continue
			if drawn and saber.source_path.get_file() in LANCER_POSES:
				lance_age = saber.extension_age
			saber.detach()
			energy_sabers.erase(key)
	if not drawn: return
	for layer in active_layers:
		var key: String = layer.name
		if energy_sabers.has(key): continue
		var sprite: Sprite2D = sprites[key]
		if EnergySaber.deployed(last_texture_paths[key], sprite):
			var path: String = last_texture_paths[key]
			energy_sabers[key] = EnergySaber.new(sprite, clock, path, lance_age if path.get_file() in LANCER_POSES else 0.0)

func apply_mounted_transform(layer: Dictionary, sprite: Sprite2D) -> void:
	ensure_rig_pose()
	var base: Dictionary = rig_rest.get(layer.bone,{})
	var pose := bone_delta(layer.bone)
	var offset: Dictionary = layer.get("offset",{})
	var angle := deg_to_rad(float(base.get("endDirOffset",0))+float(base.get("drawDirOffset",0))+float(pose.get("dir",0)))
	sprite.position = Vector2(float(base.get("y",0))+float(pose.get("y",0)),float(base.get("x",0))+float(pose.get("x",0))-float(layer.get("height",0))-float(pose.get("height",0)))+Vector2(float(offset.get("y",0)),float(offset.get("x",0))).rotated(angle)
	sprite.rotation=angle+PI/2+deg_to_rad(float(layer.get("rotation",0)))
	sprite.scale=Vector2(float(layer.get("scaleX",1)),float(layer.get("scaleY",1)))*float(layer.get("scale",1))
	sprite.z_index=int(float(layer.get("order",0))*10)

func contact_layer(layer: Dictionary, sprite: Sprite2D) -> Transform2D:
	if battle_rig != null:
		ensure_rig_pose()
		var binding: LayerTransform = compiled[layer.name]
		return binding.contact_transform(battle_frame.values)
	apply_layer_transform(layer, sprite)
	return sprite.transform

func apply_layer_transform(layer: Dictionary, sprite: Sprite2D) -> void:
	if hierarchical and not rig_batch_active: ensure_rig_pose()
	var data: LayerTransform = compiled[layer.name]
	if battle_rig != null:
		# A physics query may update just one layer between two render passes.
		if submitted_frame != battle_frame: submitted_frame = null
		# Native submissions bypass the single-layer script cache.
		if native_layers != null: data.last_x = INF
		data.submit(battle_frame.values, clock, moving and not dead and not actor.in_space and not actor.abilities.flying and not actor.parts.boost_pose)
		return
	var p := bone_delta(layer.bone)
	var frame := int(clock * data.fps) % sprite.hframes if data.animated else data.frame
	if data.movement_only and (not moving or dead or actor != null and (actor.in_space or actor.abilities.flying or actor.parts.boost_pose)):
		frame = 0
	if sprite.frame != frame: sprite.frame = frame
	if last_layer_pose.get(layer.name) == p: return
	last_layer_pose[layer.name] = p
	var direction := float(p.get("dir", 0))
	var angle := deg_to_rad(data.direction + direction) if hierarchical else deg_to_rad(data.direction) + deg_to_rad(direction)
	var x := float(p.get("x", 0))
	var y := float(p.get("y", 0))
	var height := float(p.get("height", 0))
	# Preserve the original precision and composition order for collision mounts.
	if hierarchical:
		sprite.position = Vector2(data.y + y, data.x + x - data.height - height) + data.offset.rotated(angle)
		sprite.rotation = angle + PI/2 + data.rotation
	else:
		sprite.position = Vector2(data.y, data.x) + Vector2(y, x - data.height - height) + data.offset.rotated(angle)
		sprite.rotation = angle + (PI/2 + data.rotation)
	sprite.scale = data.scale

func play_attack(clip: String) -> void:
	attack_clip = clip
	attack_time = 0.0

# Muzzle points belong to the weapon and use its sprite-local coordinates.
# A unit may rename the equipped layer; bind to its unique held visual without
# copying the muzzle into unit data or selecting a holstered weapon sprite.
func spin_barrel(slot: int) -> void:
	if actor == null or slot < 0 or slot >= model.weapons.size(): return
	if rotor != null and rotor.slot == slot:
		rotor.fire(clock)
		return
	var w: Dictionary = model.weapons[slot]
	var mounts: Array = w.get("muzzle", {}).get("mounts", [])
	if mounts.is_empty(): return
	var layer := muzzle_layer(w, mounts[0])
	var path := str(last_texture_paths.get(layer,"")).get_file()
	if not RotaryBarrel.supports(path): return
	if rotor != null:
		rotor.hide()
		rotor.queue_free()
	rotor = RotaryBarrel.new(slot, path)
	sprites[layer].add_child(rotor)
	rotor.fire(clock)

func muzzle_layer(weapon: Dictionary, muzzle: Dictionary) -> String:
	if muzzle.has("submergedLayer") and actor != null and actor.submerged:
		return str(muzzle.submergedLayer)
	var declared := str(muzzle.get("layer", ""))
	if declared.is_empty() or sprites.has(declared): return declared
	var key := str(weapon.id) + "|" + declared
	if muzzle_layer_aliases.has(key): return muzzle_layer_aliases[key]
	# Imported kits can namespace a portable layer while keeping its original
	# muzzle ID. Prefer the exact equipped copy over unrelated held layers.
	var equipped := str(weapon.id) + "_" + declared
	var candidates: Array[String] = []
	for layer in render_layers:
		if str(layer.name).contains("NotUsing") or layer.get("hidden",false): continue
		var rule: Dictionary = layer.get("weaponVisual", {})
		if str(rule.get("mode", "inherit")) in ["hidden", "holstered"]: continue
		if str(layer.name) == equipped and sprites.has(equipped):
			muzzle_layer_aliases[key] = equipped
			return equipped
		var owner = layer.get("visibleWhen", {}).get("heldWeapon", "")
		var matches: bool = str(weapon.id) in owner if owner is Array else owner is String and owner == str(weapon.id)
		if str(rule.get("mode", "inherit")) in ["held", "mount"]:
			matches = VisualRules.held(rule, str(weapon.id))
		if matches: candidates.append(str(layer.name))
	var resolved := candidates[0] if candidates.size() == 1 else declared
	muzzle_layer_aliases[key] = resolved
	return resolved

func scale_at_height(elevation: float) -> float:
	# Naval units have a rest height of zero, MS use one.
	var rest := 0.0 if world_scale > ShipScale.WORLD else 1.0
	return world_scale * clampf(1.0 + (elevation - rest) * 0.008, 0.85, 1.65)

# The observer's height must never change barrel origins or shield collision.
func combat_transform() -> Transform2D:
	var basis := global_transform
	# Remote visual anticipation must never move the shield or muzzle query.
	if replica_lead != Vector2.ZERO:
		basis.origin -= actor.global_transform.basis_xform(replica_lead)
	if actor != null and actor.relief != null:
		var size_factor := scale_at_height(actor.elevation)
		basis = basis.scaled_local(Vector2.ONE*(size_factor/scale.x))
	return basis

func displayed_muzzle(origin: Vector2) -> Vector2:
	if actor == null or actor.relief == null: return origin
	var pivot := global_position + Vector2.DOWN*actor.elevation
	return pivot+(origin-pivot)*(global_transform.x.length()/combat_transform().x.length())

func muzzle_position(index: int = -1, barrel: int = 0, round_index: int = -1) -> Vector2:
	update_pose(0, false)
	if index < 0: index = weapon_slot
	var weapon: Dictionary = model.weapons[clampi(index, 0, model.weapons.size() - 1)]
	var muzzle: Dictionary = weapon.get("muzzle", EMPTY_SPEC)
	if muzzle.has("mounts") and not muzzle.mounts.is_empty(): muzzle = muzzle.mounts[barrel % muzzle.mounts.size()]
	var bound_layer := muzzle_layer(weapon, muzzle)
	if not bound_layer.is_empty() and sprites.has(bound_layer):
		var mount_layer: Dictionary = layer_specs[bound_layer]
		var basis: Transform2D
		if VisualRules.mode(mount_layer) == "mount":
			apply_mounted_transform(VisualRules.resolve(mount_layer, str(weapon.id)), sprites[bound_layer])
			basis = sprites[bound_layer].transform
			# A secondary muzzle can temporarily place a mount at a different offset.
			if battle_rig != null: last_art_key = -1
		elif last_pose_window >= 0 and actor != null and not actor.is_player and not actor.viewer_locked:
			# A throttled rig holds all its parts together until the next sample.
			basis = contact_layer(mount_layer, sprites[bound_layer])
		else:
			# Full-rate guns must place the physical barrel on this firing pose
			# immediately, before the shell and flash are emitted in the same tick.
			apply_layer_transform(mount_layer, sprites[bound_layer])
			basis = sprites[bound_layer].transform
		var point: Dictionary = muzzle.get("point", EMPTY_SPEC)
		return combat_transform() * basis * Vector2(float(point.get("x", 0)), float(point.get("y", 0))) + Vector2(0, actor.elevation if actor != null else 0)
	ensure_rig_pose()
	var base: Dictionary = rig_rest.get(muzzle.get("bone", "Body"), {})
	var pose := bone_delta(muzzle.get("bone", "Body"))
	var offset: Dictionary = muzzle.get("offset", EMPTY_SPEC)
	var angle := deg_to_rad(float(base.get("endDirOffset", 0)) + float(base.get("drawDirOffset", 0)) + float(pose.get("dir", 0)))
	var local := Vector2(float(base.get("y", 0)) + float(pose.get("y", 0)), float(base.get("x", 0)) + float(pose.get("x", 0)))
	if round_index < 0: round_index = barrel
	var lateral := float(offset.get("x", 0)) + (float(muzzle.get("alternatingOffsetX", 0)) if round_index % 2 else 0.0)
	local += Vector2(float(offset.get("y", 0)) - (5.0 if weapon.get("parameters", EMPTY_SPEC).get("kind", "") == "head_vulcan" else 0.0), lateral).rotated(angle)
	return combat_transform() * local + Vector2(0, actor.elevation if actor != null else 0)

# Array.has is type-strict, whereas JSON indices are floats and live
# display indices are ints. Keep both positive and negative tests symmetric.
static func _matches_any(values: Array, actual: Variant) -> bool:
	if actual is int or actual is float:
		for value in values:
			if (value is int or value is float) and actual == value: return true
		return false
	return values.has(actual)

func layer_visible(layer: Dictionary, vars: Dictionary = {}) -> bool:
	if layer.get("hidden", false): return false
	if actor != null and actor.cargo != null:
		var conditions: Dictionary = layer.get("visibleWhen",{})
		var hand := str(layer.bone) in ["RightWeapon","ArmR_WeaponRoot","LeftWeapon","ArmL_WeaponRoot"]
		if hand and VisualRules.mode(layer) == "inherit" and not layer.get("shieldMounted",false) and not conditions.has("shieldVisible") and not layer.get("bodyMounted",false) and not "NotUsing" in layer.name:
			return false
	if layer.get("shieldMounted", false) and not shield_visible: return false
	if hammer != null and vars.get("hammerOut", false) and (layer.get("tetherWeapon") == HammerThrow.ID or HammerThrow.ID in layer.get("equipmentOwners", [])): return false
	if dead and layer.name in ["Eye", "Mortar_Eye"]: return false
	if actor != null and not actor.broken_parts.is_empty():
		if actor.broken_parts.has(actor.parts.layers.get(layer.name, "")): return false
		for part in layer.get("requiredParts", []):
			if actor.broken_parts.has(part): return false
	if layer.has("ammoWeapon"):
		var loaded := ammo_loaded(str(layer.ammoWeapon), int(layer.get("ammoMinimum", 1)))
		if loaded != (str(layer.get("ammoState","loaded")) == "loaded"):return false
	var visual_mode := VisualRules.mode(layer) if layer.has("weaponVisual") else "inherit"
	if vars.is_empty() and (layer.has("visibleWhen") or visual_mode != "inherit"): vars = visibility_state()
	var ammo_mount: bool = layer.has("ammoWeapon") and layer.get("visibleWhen", {}).has("weaponDisplayIndex")
	if ammo_mount:
		var holstered := layer.visibleWhen.weaponDisplayIndex is Dictionary
		if (str(vars.get("heldWeapon", "")) == str(layer.ammoWeapon)) == holstered:return false
	if visual_mode != "inherit" and not VisualRules.visible(layer, str(vars.get("heldWeapon",""))): return false
	if str(layer.name).contains("Boost") and not boosting: return false
	if not layer.has("visibleWhen"): return true
	for key in layer.visibleWhen:
		# A surviving shield weapon keeps its original bone and muzzle after armor loss.
		if key == "shieldVisible" and layer.has("damagedTexture"): continue
		if ammo_mount and key == "weaponDisplayIndex":continue
		if visual_mode != "inherit" and key in ["heldWeapon","weaponDisplayIndex","heldAttacking"]: continue
		var expected = layer.visibleWhen[key]
		var actual = vars.get(key)
		if key == "weaponDisplayIndex" and clock < wrist_until and not dead and layer.name in ["ArmL", "ArmR", "ArmL_MG", "ArmR_MG"]:
			actual = 3 if wrist_barrel == 0 else 2
		if expected is Array:
			if not _matches_any(expected, actual): return false
		elif expected is Dictionary:
			var excluded = expected.get("not")
			if excluded is Array:
				if _matches_any(excluded, actual): return false
			elif (typeof(actual) == typeof(excluded) or (actual is int or actual is float) and (excluded is int or excluded is float)) and actual == excluded: return false
		elif actual != expected: return false
	return true

func ammo_loaded(weapon_id: String, minimum: int = 1) -> bool:
	if actor == null or actor.arsenal == null:return true
	for index in range(model.weapons.size()):
		if str(model.weapons[index].id)==weapon_id:
			return index < actor.ammo.size() and actor.ammo[index] >= minimum
	return false

func held_attacking() -> bool:
	return (not attack_clip.is_empty() and clock >= wrist_until) or actor != null and (actor.order_scoped or not actor.clash.is_empty())

func display_index(weapon: Dictionary, attacking: bool) -> int:
	var index := int(weapon.get("readyDisplayIndex", weapon.get("displayIndex", 0)))
	if attacking: index = int(weapon.get("displayIndex", index))
	if actor != null and actor.arsenal != null and actor.arsenal.combo >= 0:
		index = int(actor.arsenal.current_stage().get("displayIndex", index))
	elif actor == null and not attack_clip.is_empty():
		# Editor previews play individual clips without a weapon controller.
		for stage in weapon.get("combos", []):
			if stage.get("clip", "") == attack_clip:
				return int(stage.get("displayIndex", index))
	return index

func visibility_flags(mask: int) -> int:
	var flags := SHIELD if shield_visible else 0
	if mask == SHIELD: return flags
	if actor != null and not dead:
		if mask & SCOPE_ACTIVE and actor.order_scoped and preload("res://scripts/core/launcher_rules.gd").kind(actor.weapon_data())=="sniper":
			flags |= SCOPE_ACTIVE
		if mask & (POD_OPEN|ANCHOR_LEFT|ANCHOR_RIGHT):
			var battle = actor.get_parent()
			if battle is WarBattleWorld and battle.projectile_system != null:
				if mask & POD_OPEN:
					for job in actor.arsenal.jobs:
						if job.get("payload",{}).get("delivery",{}).get("kind")=="pod": flags |= POD_OPEN
					for pod in battle.projectile_system.modules.groups:
						if pod.owner==actor and pod.weapon.delivery.kind=="pod" and pod.age<0.55: flags |= POD_OPEN
				if mask & (ANCHOR_LEFT|ANCHOR_RIGHT):
					for tether in battle.projectile_system.tethers:
						if tether.owner!=actor: continue
						match tether.weapon.projectile.tether.get("layer",""):
							"AnchorL_2": flags |= ANCHOR_LEFT
							"AnchorR_2": flags |= ANCHOR_RIGHT
	if mask & HAMMER_OUT and hammer != null and actor != null:
		var world = actor.get_parent()
		if world is WarBattleWorld and world.projectile_system != null:
			for tether in world.projectile_system.tethers:
				if tether.owner == actor and tether.weapon.id == HammerThrow.ID:
					flags |= HAMMER_OUT
					break
	if mask & VISOR_CLOSED:
		if dead or (actor != null and ((actor.parked_by >= 0 and clock >= SensorFlash.DURATION) or (attack_clip == "EnterPilot" and attack_time < _sensor_startup()))):
			flags |= VISOR_CLOSED
	if not dead and mask & (MOVING | SUSTAINED | THRUST):
		if moving: flags |= MOVING | SUSTAINED
		if boosting:
			flags |= THRUST
			if actor != null and actor.motor.hover: flags |= MOVING
	if mask & SUBMERGED and actor != null and actor.submerged: flags |= SUBMERGED
	if mask & LANDED:
		var on_land := preview_on_land
		if actor != null:
			on_land = actor.elevation <= (8.0 if actor.motor.hover else 1.1) and not actor.submerged and not actor.in_space
		if on_land: flags |= LANDED
	if mask & ARTILLERY and actor != null and actor.arsenal != null and actor.arsenal.artillery_slot >= 0:
		flags |= ARTILLERY
	return flags & mask

func ammo_visibility_changed() -> bool:
	var ready: Array = last_visibility.ammo_ready
	if actor == null or actor.arsenal == null: return not ready.is_empty()
	if ready.size() != actor.ammo.size(): return true
	for i in ready.size():
		if ready[i] != mini(actor.ammo[i], 2): return true
	return false

func visibility_state(include_ammo := true) -> Dictionary:
	var weapon: Dictionary = model.weapons[clampi(weapon_slot, 0, model.weapons.size() - 1)]
	var attacking := held_attacking()
	return make_visibility(weapon, attacking, display_index(weapon, attacking), visibility_flags(-1), include_ammo)

func make_visibility(weapon: Dictionary, attacking: bool, display: int, flags: int, include_ammo: bool) -> Dictionary:
	if actor != null and actor.cargo != null:
		weapon = EMPTY_HANDS
		attacking = false
		display = -1
	var vars := {"kit": model.kit, "hammerOut": bool(flags & HAMMER_OUT), "heldWeapon": weapon.id, "heldAttacking": attacking, "weaponDisplayIndex": display,
		"scopeActive":bool(flags & SCOPE_ACTIVE), "podOpen":bool(flags & POD_OPEN), "anchorLeftOut":bool(flags & ANCHOR_LEFT), "anchorRightOut":bool(flags & ANCHOR_RIGHT),
		"shieldVisible": bool(flags & SHIELD), "visorClosed": bool(flags & VISOR_CLOSED), "moving": bool(flags & MOVING),
		"thrustActive": bool(flags & THRUST), "sustainedThrust": bool(flags & SUSTAINED),
		"onLand": bool(flags & LANDED), "submerged": bool(flags & SUBMERGED), "phaseShiftActive": false, "opticalCamouflage": false, "artilleryActive": bool(flags & ARTILLERY)}
	if include_ammo:
		vars.ammo_ready = []
		if actor != null and actor.arsenal != null:
			# Twin launchers change art after the first round as well as the last.
			for count in actor.ammo: vars.ammo_ready.append(mini(count, 2))
	return vars

func blend_native(base: Dictionary, action: Dictionary, weight: float, lower_only: bool = false, upper_only: bool = false) -> Dictionary:
	var result := base.duplicate()
	const lower := ["Pelvis", "LeftLeg", "RightLeg", "LeftFoot", "RightFoot"]
	# Strafing during fire only overrides the pelvis and legs.
	var targets: Variant = lower if lower_only else action
	const EMPTY := {}
	for bone in targets:
		if upper_only and bone in lower: continue
		var channel = action.get(bone)
		if not channel is Dictionary: continue
		var b: Dictionary = channel
		var a: Dictionary = base.get(bone, EMPTY)
		result[bone] = {
			"x": lerpf(float(a.get("x", 0)), float(b.get("x", 0)), weight),
			"y": lerpf(float(a.get("y", 0)), float(b.get("y", 0)), weight),
			"dir": lerpf(float(a.get("dir", 0)), float(b.get("dir", 0)), weight),
			"height": lerpf(float(a.get("height", 0)), float(b.get("height", 0)), weight)
		}
	return result

func native_sample(samples: Array, progress: float) -> Dictionary:
	var frame := clampf(progress,0,1)*(samples.size()-1)
	var index := int(frame)
	return blend_native(samples[index],samples[mini(index+1,samples.size()-1)],frame-index)

const SWITCH_CURVE := [[0, 125], [0.16666667, -5], [0.2, 0]]
const DRAW_BONES := [["RightArm", "RightWeapon", "RightShoulder"], ["LeftArm", "LeftWeapon", "LeftShoulder"]]
# Original draw gesture applied over the live pose, without baked idle motion.
func switch_pose(base: Dictionary, progress: float) -> Dictionary:
	var u := clampf(progress, 0, 1)
	if u <= 0 or u >= 1: return base
	var reach := minf(1, u / 0.22)
	var draw := PoseSampler.sample_curve(SWITCH_CURVE, maxf(0, (u - 0.22) / 0.78) * 0.2)
	var degrees := draw * reach * reach * (3 - 2 * reach) * 0.35
	var weight := pow(sin(PI * u), 2)
	var weapon: Dictionary = actor.weapon_data()
	var dual: bool = str(weapon.get("id", "")).contains("Double")
	for step in weapon.get("attack", {}).get("steps", []):
		if "leftArm" in step.get("requiredParts", []): dual = true
	var result := base.duplicate()
	var skeleton: Dictionary = rig_rest
	for side in (2 if dual else 1):
		var bones: Array = DRAW_BONES[side]
		if not skeleton.has(bones[0]): continue
		var sign_value := 1.0 if side == 0 else -1.0
		var turn := degrees * sign_value
		var radians := deg_to_rad(turn)
		var arm: Dictionary = skeleton[bones[0]]
		var arm_pose: Dictionary = base.get(bones[0], {})
		var pivot := Vector2(float(arm.get("x", 0)) + float(arm_pose.get("x", 0)), float(arm.get("y", 0)) + float(arm_pose.get("y", 0)))
		for bone in bones:
			if not skeleton.has(bone): continue
			var rest: Dictionary = skeleton[bone]
			var value: Dictionary = base.get(bone, {}).duplicate()
			var origin := Vector2(float(rest.get("x", 0)), float(rest.get("y", 0)))
			var local := origin + Vector2(float(value.get("x", 0)), float(value.get("y", 0))) - pivot
			var offset := pivot + local.rotated(-radians) - origin - Vector2(sign_value * weight, 1.5 * weight)
			value.x = offset.x; value.y = offset.y; value.dir = float(value.get("dir", 0)) + turn
			result[bone] = value
	return result

func bone_delta(id: String) -> Dictionary:
	if battle_rig != null:
		return battle_frame.delta(battle_rig.offsets.get(id, 0))
	return (rig_pose if hierarchical else current_pose).get(id, {})

func ensure_rig_pose() -> void:
	if rig_batch_active: return
	if not hierarchical: return
	var legacy: bool = default_legacy if battle_rig != null else model.unit.get("rig", EMPTY_SPEC).get("animationSpace", "legacy-model") != "local"
	if current_pose.has("$space"): legacy = current_pose["$space"] != "local"
	if battle_rig != null:
		if battle_frame != null and is_same(battle_frame.pose, current_pose) and battle_frame.legacy == legacy: return
		if last_sample != null and is_same(current_pose, last_sample.pose):
			battle_frame = battle_rig.bake(current_pose, legacy, last_sample.get_instance_id(), last_sample.clip_key, last_sample.frame)
		else:
			battle_frame = battle_rig.solve(current_pose, legacy, hash(current_pose))
		return
	var world = Rig.worlds(model.unit.skeleton, current_pose, rig_rest, legacy)
	rig_pose = {}
	for id in world:
		var base: Dictionary = rig_rest.get(id, {})
		rig_pose[id] = {"x": float(world[id].x) - float(base.get("x", 0)), "y": float(world[id].y) - float(base.get("y", 0)),
			"dir": Rig.angle(world[id]) - Rig.angle(base), "height": float(world[id].get("height", 0))}

# Keep column order in sync with snapshot_schema.VISUAL_FIELDS.
func snapshot_columns() -> Array:
	return [clock,
		attack_clip,
		attack_time,
		attack_rate,
		state_clip,
		dead,
		moving,
		boosting,
		guarding,
		weapon_slot,
		shield_visible]
