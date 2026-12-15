extends Node2D
const Rig = preload("res://scripts/core/unit_rig.gd")
var rig_rest: Dictionary = {}
var rig_pose: Dictionary = {}
var rig_pose_key := 0
var hierarchical := false
var rig_batch_active := false

const VisualRules = preload("res://scripts/core/weapon_visual_rules.gd")
const PaintRules = preload("res://scripts/network/unit_paints.gd")

const POSE_CACHE_LIMIT := 8192
static var pose_cache: Dictionary = {}
static var pose_keys: Array[Vector2i] = []
static var pose_cursor := 0
static var animation_ids: Dictionary = {}
var local_animation_ids: Dictionary = {}
var layers: Array = []
var sprites: Dictionary = {}
var sprite_pool:Array[Sprite2D]=[]
var layer_specs: Dictionary = {}
var muzzle_layer_aliases: Dictionary = {}
var compiled: Dictionary = {}
var render_layers: Array = []
var shadow_layers:Array=[]
var active_layers: Array = []
var resolved_layers:Dictionary={}
var last_art_key:=-1
var last_visibility: Dictionary = {}
var last_parts := 0
var last_layer_pose: Dictionary = {}
var last_texture_paths: Dictionary = {}
var last_submit_tick := -1
var evaluated_pose_key := 0
var pose_valid := false
var primary_id := "EF_BeamSprayGun"
var weapon_slot := 0
var shield_visible := true
var boosting := false
var moving := false
var guarding := false
var dead := false
var attack_clip := ""
var attack_time := 0.0
var clock := 0.0
var model: Dictionary = {}
var paint_overrides: Dictionary = {}
var actor: WarCombatActor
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
var pose_accumulator:=0.0
var distant_pose_interval:=DISTANT_POSE_INTERVAL
var idle_hold_until := 0.0
var idle_hold_pose: Dictionary = {}

func _paint_changed(owner: int, unit: String) -> void:
	if actor == null or actor.owner_peer != owner or str(actor.config.get("unit", "")) != unit:
		return
	refresh_layer_textures()

func refresh_layer_textures() -> void:
	for layer in sprites:
		var path := str(last_texture_paths.get(layer, ""))
		if not path.is_empty():
			sprites[layer].texture = _layer_texture(str(layer), path)

func _layer_texture(layer: String, path: String) -> Texture2D:
	if not LobbyClient.worker_ticket.is_empty():
		return null
	if not paint_overrides.is_empty() and paint_overrides.has(PaintRules.part_key(path, layer)):
		return paint_overrides[PaintRules.part_key(path, layer)]
	if paint_overrides.has(path):
		return paint_overrides[path]
	if actor != null and (actor.is_player or actor.owner_peer > 0):
		var unit := str(actor.config.get("unit", ""))
		var scheme := str(actor.config.get("paint_scheme", "default"))
		var custom: Texture2D = PaintRules.local_texture(unit, path, scheme, layer) if actor.is_player else LobbyClient.paint_texture(actor.owner_peer, unit, layer, path, scheme)
		if custom != null:
			return custom
	return preload("res://scripts/rendering/unit_texture_atlas.gd").texture(path)

func build_model() -> void:
	hierarchical = model.unit.skeleton.values().any(func(b): return b.has("parent"))
	rig_rest = Rig.worlds(model.unit.skeleton)
	rig_pose = {}; rig_pose_key = 0
	idle_hold_until = 0; idle_hold_pose = {}
	pose_valid = false
	local_animation_ids.clear()
	# Reuse a bounded set of layer sprites when a unit redeploys or changes form.
	for index in range(sprite_pool.size()):
		sprite_pool[index].hide();sprite_pool[index].name="PooledLayer_%d"%index
	var used_sprites:=0
	layers.clear();shadow_layers.clear();muzzle_layer_aliases.clear()
	sprites.clear(); layer_specs.clear(); compiled.clear(); render_layers.clear(); active_layers.clear(); last_visibility.clear(); last_layer_pose.clear(); last_texture_paths.clear(); last_submit_tick = -1
	resolved_layers.clear();last_art_key=-1
	scale = Vector2.ONE * 2.6
	# Layer names are the identity used by pose, visibility and muzzle lookup.
	# Resolve overrides before allocating sprites so a duplicate cannot leave an
	# untracked sprite at the origin. The last drawable definition wins.
	var drawable_layers := {}
	for layer in model.unit.layers:
		# Loadout-hidden equipment cannot become visible without build_model().
		# Do not create dormant Sprite2D nodes for the entire armory per actor.
		if layer.get("hidden", false): continue
		# Flame is rendered procedurally by propulsion_effects, including system colors.
		if str(layer.name).contains("Boost"): continue
		var file: String = model.unit.materials.textures.get(layer.texture, "")
		if file.is_empty(): continue
		drawable_layers[layer.name] = layer
	for layer in drawable_layers.values():
		var file: String = model.unit.materials.textures[layer.texture]
		var sprite:Sprite2D
		if used_sprites<sprite_pool.size():sprite=sprite_pool[used_sprites]
		else:
			sprite=Sprite2D.new();add_child(sprite);sprite_pool.append(sprite)
		used_sprites+=1
		sprite.frame=0;sprite.position=Vector2.ZERO;sprite.rotation=0;sprite.scale=Vector2.ONE;sprite.show()
		sprite.texture = _layer_texture(str(layer.name), file)
		last_texture_paths[layer.name] = file
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.name = str(layer.name).validate_node_name()
		sprite.hframes = int(layer.get("frames", 1))
		sprite.z_index = int(float(layer.order) * 10)
		sprite.modulate = Color(1,1,1,float(layer.get("alpha", 1.0)))
		sprites[layer.name] = sprite
		layers.append(layer); layer_specs[layer.name] = layer
		var base: Dictionary = rig_rest.get(layer.bone,{})
		var offset: Dictionary = layer.get("offset",{})
		compiled[layer.name] = {"origin":Vector2(float(base.get("y",0)),float(base.get("x",0))),"angle":deg_to_rad(float(base.get("endDirOffset",0))+float(base.get("drawDirOffset",0))),"offset":Vector2(float(offset.get("y",0)),float(offset.get("x",0))),"height":float(layer.get("height",0)),"rotation":PI/2+deg_to_rad(float(layer.get("rotation",0))),"scale":Vector2(float(layer.get("scaleX",1)),float(layer.get("scaleY",1)))*float(layer.get("scale",1))}
		if not layer.get("hidden",false): render_layers.append(layer)
		else: sprite.hide()
	update_pose(0.0)
	for layer in render_layers:
		if not layer.get("shadowCaster",true) or layer.has("frameFps") or str(layer.name).contains("Boost"):continue
		var conditions:Dictionary=layer.get("visibleWhen",{})
		if conditions.has("sustainedThrust") or conditions.has("moving"):continue
		var sprite:Sprite2D=sprites[layer.name]
		if sprite.texture==null:continue
		var cell:=sprite.texture.get_size()/Vector2(sprite.hframes,sprite.vframes)
		shadow_layers.append({"sprite":sprite,"texture":sprite.texture,"frame":sprite.frame,"rect":Rect2(-cell/2,cell),"source":Rect2(Vector2(sprite.frame_coords)*cell,cell)})

func sample_curve(points: Array, time: float) -> float:
	if points.is_empty():
		return 0.0
	if time <= float(points[0][0]):
		return float(points[0][1])
	for index in range(points.size() - 1):
		var a: Array = points[index]
		var b: Array = points[index + 1]
		if time <= float(b[0]):
			var duration := float(b[0]) - float(a[0])
			var t := (time - float(a[0])) / maxf(duration, 0.00001)
			if a.size() >= 4 and b.size() >= 4:
				if a[3] == null or b[2] == null:
					return float(a[1])
				var m := duration * float(a[3])
				var n := duration * float(b[2])
				return (2*t*t*t-3*t*t+1)*float(a[1]) + (t*t*t-2*t*t+t)*m + (-2*t*t*t+3*t*t)*float(b[1]) + (t*t*t-t*t)*n
			return lerpf(float(a[1]), float(b[1]), t)
	return float(points[-1][1])

func pose_for(clip_name: String, time: float, loop: bool = true) -> Dictionary:
	clip_name = str(model.unit.get("animationBindings", {}).get(clip_name, clip_name))
	var clip: Dictionary = model.unit.get("animationOverrides", {}).get(clip_name, model.animations.get(clip_name, {}))
	if clip.is_empty():
		return {}
	var t := fmod(time, float(clip.duration)) if loop else minf(time, float(clip.duration))
	var frame := roundi(t * 60.0)
	# Curves are shared across many units/loadouts. Intern exact data once per model.
	if not local_animation_ids.has(clip_name):
		var signature := JSON.stringify(clip)
		if not animation_ids.has(signature): animation_ids[signature] = animation_ids.size()
		local_animation_ids[clip_name] = animation_ids[signature]
	var cache_key := Vector2i(int(local_animation_ids[clip_name]), frame)
	if pose_cache.has(cache_key):
		return pose_cache[cache_key]
	t = float(frame) / 60.0
	var result := {}
	if clip.has("space"): result["$space"] = clip.space
	for bone in clip.get("curves", {}):
		result[bone] = {}
		for field in clip.curves[bone]:
			result[bone][field] = sample_curve(clip.curves[bone][field], t)
	if pose_keys.size() < POSE_CACHE_LIMIT:
		pose_keys.append(cache_key)
	else:
		pose_cache.erase(pose_keys[pose_cursor]); pose_keys[pose_cursor] = cache_key
		pose_cursor = (pose_cursor + 1) % POSE_CACHE_LIMIT
	pose_cache[cache_key] = result
	return result

# Advance authoritative animation time without submitting render transforms.
func advance_animation(delta: float) -> void:
	if actor != null and not actor.clash.is_empty(): return
	if actor != null and actor.stun_remaining <= 0 and state_clip in ["Common_Daze", "Common_Stagger", "Common_Stun"]:
		state_clip = ""; idle_hold_pose = {}; idle_hold_until = 0; pose_valid = false
	if actor != null and actor.arsenal != null and not actor.arsenal.counter_stance and state_clip == "Common_Guard_A_L":
		state_clip = ""; pose_valid = false
	clock += delta
	if not attack_clip.is_empty() and not dead and state_clip.is_empty():
		attack_time += delta * attack_rate
		if attack_clip == "QuitPilot" and actor != null and actor.emergency_return_remaining >= 0:
			attack_time = minf(attack_time, float(model.animations.get("QuitPilot", {}).get("duration", 0.5)))
		elif attack_time >= float(model.animations.get(attack_clip,{}).get("duration",0.5)) and not (actor != null and actor.arsenal != null and actor.arsenal.melee_active()): attack_clip = ""

func clash_pose() -> Dictionary:
	return {
	"Body":{"x":0.0,"y":-0.5,"dir":-30.0},"Head":{"x":0.0,"y":-0.5,"dir":0.0},"Eye":{"x":0.0,"y":-0.5,"dir":0.0},
	"Pelvis":{"x":0.0,"y":0.0,"dir":0.0},"RightArm":{"x":-2.0,"y":6.5,"dir":-20.0},"RightShoulder":{"x":-1.5,"y":4.5,"dir":-10.0},
	"RightWeapon":{"x":0.0,"y":0.0,"dir":-20.0},"LeftArm":{"x":1.2,"y":-5.0,"dir":-30.0},"LeftShoulder":{"x":1.2,"y":-5.0,"dir":-30.0},
	"LeftWeapon":{"x":1.2,"y":-5.0,"dir":-30.0},"LeftLeg":{"x":-1.0,"y":-3.0,"dir":-12.0},"LeftFoot":{"x":-1.0,"y":-3.0,"dir":-12.0},
	"RightLeg":{"x":0.0,"y":3.0,"dir":-4.0},"RightFoot":{"x":0.0,"y":3.0,"dir":-4.0}}

func update_pose(delta: float, apply_sprites: bool = true) -> void:
	advance_animation(delta)
	if actor != null and not actor.clash.is_empty():
		var custom: Dictionary = pose_for("Melee_Clash", float(actor.clash.record.elapsed))
		current_pose = custom if not custom.is_empty() else clash_pose()
		if apply_sprites: apply_pose()
		return
	if actor != null and actor.arsenal != null:
		var reload_time: float = actor.arsenal.reloads[actor.slot] if actor.slot < actor.arsenal.reloads.size() else 0.0
		var key := hash([clock, attack_time, attack_clip, state_clip, weapon_slot, actor.order_scoped, moving, boosting, guarding, dead, actor.elevation, actor.velocity, actor.facing, actor.arsenal.combo_age, reload_time, actor.arsenal.switch_remaining, actor.abilities.age, actor.abilities.active.get("id", ""), actor.stun_remaining, actor.arsenal.counter_stance, actor.arsenal.combo, hash(actor.turret_angles), actor.arsenal.artillery_slot, actor.arsenal.artillery_age])
		if pose_valid and evaluated_pose_key == key:
			if apply_sprites: apply_pose()
			return
		evaluated_pose_key = key; pose_valid = true
	var clip := "Common_Idle"
	var hover: bool = actor != null and actor.motor != null and actor.motor.hover and not actor.submerged and not actor.in_space
	if guarding:
		clip = "Guard"
	elif boosting or moving and hover or actor != null and (actor.in_space or actor.elevation > 2):
		clip = "OnMovingReversing" if actor != null and actor.velocity.dot(Vector2.from_angle(actor.facing)) < -1 and model.animations.has("OnMovingReversing") else "OnMoving"
	elif guarding:
		clip = "Guard"
	elif moving:
		clip = "OnMovingWalk"
	if not state_clip.is_empty(): clip = state_clip
	if dead:
		clip = "Common_Dead"
	var pose := pose_for(clip, clock, not dead and state_clip.is_empty())
	if actor != null and actor.order_scoped and not dead and state_clip.is_empty() and not guarding:
		var held: Dictionary = actor.weapon_data()
		var hold_clip := str(held.get("scopeClip", held.get("clip", "")))
		var holding := pose_for(hold_clip, float(held.get("scopePoseTime", 0)), false)
		if not holding.is_empty(): pose = blend_native(pose, holding, 1, false, true)
	if not attack_clip.is_empty() and not dead and state_clip.is_empty():
		if actor != null and actor.arsenal != null and actor.arsenal.melee_active():
			var stage: Dictionary = actor.arsenal.current_stage()
			var age: float = actor.arsenal.combo_age
			var hit_start := float(stage.get("hitStart", 0.2))
			var windup := float(stage.get("sourceWindup", hit_start))
			attack_time = windup * age / maxf(0.001, hit_start) if age < hit_start else windup + (age - hit_start) * float(stage.get("playbackRate", 1))
		pose = pose_for(attack_clip, attack_time, false).duplicate()
		if moving and not (actor != null and (actor.tackle_remaining > 0 or actor.arsenal != null and actor.arsenal.melee_active())):
			var legs := pose_for("OnMoving" if boosting or hover or actor != null and actor.in_space else "OnMovingWalk", clock)
			for bone in ["LeftFoot", "RightFoot", "LeftLeg", "RightLeg"]:
				pose[bone] = legs.get(bone, {})
		if attack_clip != "QuitPilot" or actor == null or actor.emergency_return_remaining < 0:
			if attack_time >= float(model.animations.get(attack_clip, {}).get("duration", 0.5)) and not (actor != null and actor.arsenal != null and actor.arsenal.melee_active()):
				attack_clip = ""
	if actor != null and actor.arsenal != null and not dead and actor.stun_remaining <= 0:
		var native: Dictionary = model.unit.get("godotMotion", {})
		if moving and guarding:
			pose = pose.duplicate()
			var legs := pose_for("OnMoving" if boosting or hover or actor.in_space else "OnMovingWalk", clock)
			for bone in ["Pelvis", "LeftFoot", "RightFoot", "LeftLeg", "RightLeg"]: pose[bone] = legs.get(bone, {})
		if moving and (boosting or hover) and absf(actor.velocity.normalized().dot(Vector2.from_angle(actor.facing))) < 0.707:
			var side := "right" if actor.velocity.dot(Vector2.from_angle(actor.facing).orthogonal()) >= 0 else "left"
			if native.has(side): pose = blend_native(pose, native[side], minf(1, actor.motor.boost_age / 0.12), actor.order_scoped or not attack_clip.is_empty() or actor.arsenal.attacking() or guarding or actor.reload_remaining > 0)
		if actor.slot < actor.arsenal.reloads.size() and actor.arsenal.reloads[actor.slot] > 0 and native.has("reload"):
			var total := float(actor.weapon_data().tuning.get("reload", 1))
			var sample := native_sample(native.reload,1 - actor.arsenal.reloads[actor.slot] / maxf(0.01,total))
			pose = blend_native(pose, sample, 1, false, true)
		elif actor.arsenal.switch_remaining > 0 and actor.weapon_data().get("switchAnimation", true) and attack_clip.is_empty():
			var total := float(actor.weapon_data().tuning.get("switchTime", 0.2))
			pose = switch_pose(pose, 1 - actor.arsenal.switch_remaining / maxf(0.01, total))
	if actor != null and actor.slot < actor.arsenal.reloads.size() and actor.arsenal.reloads[actor.slot] > 0 and actor.stun_remaining <= 0 and not dead:
		var reload_clip := str(actor.weapon_data().get("reloadClip",""))
		if not reload_clip.is_empty() and model.animations.has(reload_clip):
			var progress:float = 1.0-actor.arsenal.reloads[actor.slot]/maxf(0.01,float(actor.weapon_data().tuning.get("reload",1)))
			pose=blend_native(pose,pose_for(reload_clip,progress*float(model.animations[reload_clip].duration),false),1,false,true)
	if actor != null and actor.abilities != null and not actor.abilities.active.is_empty() and not dead and actor.stun_remaining <= 0 and not actor.arsenal.attacking() and not guarding:
		var system_clip: Dictionary = model.animations.get("Common_System_A",{})
		if actor.abilities.age < float(system_clip.get("duration",0)): pose = pose_for("Common_System_A",actor.abilities.age,false)
	if actor != null and actor.arsenal != null and actor.arsenal.artillery_slot >= 0 and not dead and actor.stun_remaining <= 0:
		var mortar_weapon: Dictionary = actor.weapon_data(actor.arsenal.artillery_slot)
		var age: float = actor.arsenal.artillery_age
		var stage: Dictionary = {"time": 0.0, "clip": mortar_weapon.get("clip", "Common_Idle")}
		for item in mortar_weapon.mortar.get("animations", []):
			if float(item.time) <= age: stage = item
		pose = pose_for(str(stage.clip), maxf(0, age - float(stage.time)), false)
	var performing: bool = clip != "Common_Idle" or not attack_clip.is_empty()
	if actor != null:
		performing = performing or actor.order_scoped or actor.abilities.evasion > 0 or actor.reload_remaining > 0 or actor.arsenal.switch_remaining > 0 or actor.arsenal.artillery_slot >= 0 or actor.arsenal.melee_active()
		performing = performing or (not actor.abilities.active.is_empty() and actor.abilities.age < float(model.animations.get("Common_System_A", {}).get("duration", 0)))
	if dead:
		idle_hold_pose = {}; idle_hold_until = 0
	elif performing:
		idle_hold_pose = pose; idle_hold_until = clock + 1.0
	elif clock < idle_hold_until and not idle_hold_pose.is_empty():
		pose = idle_hold_pose
	if model.unit.get("animationBindings", {}).has(clip) and attack_clip.is_empty() and (not state_clip.is_empty() or clock >= idle_hold_until):
		pose = pose_for(clip, clock, not dead and state_clip.is_empty())
	current_pose = pose
	if actor != null and not actor.turret_angles.is_empty() and actor.arsenal.artillery_slot < 0:
		pose = pose.duplicate()
		for bone in actor.turret_angles:
			pose[bone] = {"dir": rad_to_deg(actor.turret_angles[bone]) - float(model.unit.skeleton.get(bone, {}).get("endDirOffset", 0))}
		current_pose = pose
	if not apply_sprites: return
	apply_pose()

func _process(delta: float) -> void:
	if actor==null or not actor.presentation_active or not is_visible_in_tree():return
	pose_accumulator+=delta
	if last_submit_tick==Engine.get_physics_frames():return
	var world=actor.get_parent()
	var distant:bool=not actor.is_player and actor.clash.is_empty() and world.camera!=null and (world.camera.zoom.x<0.7 or actor.position.distance_squared_to(world.camera.position)>NEAR_POSE_DISTANCE*NEAR_POSE_DISTANCE)
	if distant and pose_accumulator<distant_pose_interval:return
	pose_accumulator=fmod(pose_accumulator,distant_pose_interval) if distant and distant_pose_interval>0 else 0.0
	update_pose(0)
	last_submit_tick=Engine.get_physics_frames()

func apply_pose() -> void:
	ensure_rig_pose()
	rig_batch_active = true
	var visible_state := visibility_state()
	var active_weapon: Dictionary = model.weapons[clampi(weapon_slot, 0, model.weapons.size() - 1)]
	var parts: int = hash(actor.broken_parts) if actor != null else 0
	var visibility_changed:=visible_state != last_visibility or parts != last_parts
	if visibility_changed:
		last_visibility = visible_state; last_parts = parts; active_layers.clear()
		for layer in render_layers:
			var sprite: Sprite2D = sprites[layer.name]
			sprite.visible = layer_visible(layer, visible_state)
			if sprite.visible: active_layers.append(layer)
	var attacking:bool=not attack_clip.is_empty() or actor != null and (actor.order_scoped or not actor.clash.is_empty())
	var art_key:=weapon_slot*2+int(attacking)
	var art_changed:=visibility_changed or art_key!=last_art_key
	last_art_key=art_key
	for layer in active_layers:
		var sprite: Sprite2D = sprites[layer.name]
		if art_changed:
			var mounted:bool=layer.get("weaponVisual",{}).get("mode","inherit")=="mount"
			var shown:Dictionary=VisualRules.resolve(layer,str(active_weapon.id)) if mounted else layer
			resolved_layers[layer.name]=shown if mounted else {}
			var key:String=active_weapon.get("attackTextures",{}).get(layer.name,shown.texture) if attacking else str(shown.texture)
			var path:String=model.unit.materials.textures.get(key,"")
			if not path.is_empty() and last_texture_paths.get(layer.name,"")!=path:
				sprite.texture=_layer_texture(str(layer.name), path)
				last_texture_paths[layer.name]=path
		var mounted_layer:Dictionary=resolved_layers.get(layer.name,{})
		if not mounted_layer.is_empty():apply_mounted_transform(mounted_layer,sprite)
		else:apply_layer_transform(layer,sprite)

	rig_batch_active = false

func apply_mounted_transform(layer: Dictionary, sprite: Sprite2D) -> void:
	ensure_rig_pose()
	var base: Dictionary = rig_rest.get(layer.bone,{})
	var pose: Dictionary = rig_pose.get(layer.bone,{}) if hierarchical else current_pose.get(layer.bone,{})
	var offset: Dictionary = layer.get("offset",{})
	var angle := deg_to_rad(float(base.get("endDirOffset",0))+float(base.get("drawDirOffset",0))+float(pose.get("dir",0)))
	sprite.position = Vector2(float(base.get("y",0))+float(pose.get("y",0)),float(base.get("x",0))+float(pose.get("x",0))-float(layer.get("height",0))-float(pose.get("height",0)))+Vector2(float(offset.get("y",0)),float(offset.get("x",0))).rotated(angle)
	sprite.rotation=angle+PI/2+deg_to_rad(float(layer.get("rotation",0)))
	sprite.scale=Vector2(float(layer.get("scaleX",1)),float(layer.get("scaleY",1)))*float(layer.get("scale",1))
	sprite.z_index=int(float(layer.get("order",0))*10)

func apply_layer_transform(layer: Dictionary, sprite: Sprite2D) -> void:
	if hierarchical:
		ensure_rig_pose()
		var frame := int(clock * float(layer.frameFps)) % sprite.hframes if layer.has("frameFps") else int(layer.get("frame",0))
		if layer.get("frameWhileMoving", layer.get("onlyAnimateWhenMoving", false)) and (not moving or dead or actor != null and (actor.in_space or actor.abilities.flying)): frame = 0
		if sprite.frame != frame: sprite.frame = frame
		var solved: Dictionary = rig_pose.get(layer.bone, {})
		if last_layer_pose.has(layer.name) and last_layer_pose[layer.name] == solved: return
		last_layer_pose[layer.name] = solved
		apply_mounted_transform(layer, sprite)
		return
	var data: Dictionary = compiled[layer.name]
	var p: Dictionary = current_pose.get(layer.bone,{})
	var frame := int(clock * float(layer.frameFps)) % sprite.hframes if layer.has("frameFps") else int(layer.get("frame",0))
	if layer.get("frameWhileMoving", layer.get("onlyAnimateWhenMoving", false)) and (not moving or dead or actor != null and (actor.in_space or actor.abilities.flying)):
		frame = 0
	if sprite.frame != frame: sprite.frame = frame
	if last_layer_pose.has(layer.name) and last_layer_pose[layer.name] == p: return
	last_layer_pose[layer.name] = p
	var angle: float = data.angle + deg_to_rad(float(p.get("dir",0)))
	sprite.position = data.origin + Vector2(float(p.get("y",0)),float(p.get("x",0))-data.height-float(p.get("height",0))) + Vector2(data.offset).rotated(angle)
	sprite.rotation = angle + data.rotation
	sprite.scale = data.scale

func play_attack(clip: String) -> void:
	attack_clip = clip
	attack_time = 0.0

# Muzzle points belong to the weapon and use its sprite-local coordinates.
# A unit may rename the equipped layer; bind to its unique held visual without
# copying the muzzle into unit data or selecting a holstered weapon sprite.
func muzzle_layer(weapon: Dictionary, muzzle: Dictionary) -> String:
	var declared := str(muzzle.get("layer", ""))
	if declared.is_empty() or sprites.has(declared): return declared
	var key := str(weapon.id) + "|" + declared
	if muzzle_layer_aliases.has(key): return muzzle_layer_aliases[key]
	var candidates: Array[String] = []
	for layer in render_layers:
		if str(layer.name).contains("NotUsing"): continue
		var rule: Dictionary = layer.get("weaponVisual", {})
		if str(rule.get("mode", "inherit")) in ["hidden", "holstered"]: continue
		var owner = layer.get("visibleWhen", {}).get("heldWeapon", "")
		var matches: bool = str(weapon.id) in owner if owner is Array else owner is String and owner == str(weapon.id)
		if str(rule.get("mode", "inherit")) in ["held", "mount"]:
			matches = VisualRules.held(rule, str(weapon.id))
		if matches: candidates.append(str(layer.name))
	var resolved := candidates[0] if candidates.size() == 1 else declared
	muzzle_layer_aliases[key] = resolved
	return resolved

func muzzle_position(index: int = -1, barrel: int = 0) -> Vector2:
	update_pose(0, false)
	if index < 0: index = weapon_slot
	var weapon: Dictionary = model.weapons[clampi(index, 0, model.weapons.size() - 1)]
	var muzzle: Dictionary = weapon.get("muzzle", {"bone": "Body", "offset": {"x": 0, "y": 0}})
	if muzzle.has("mounts") and not muzzle.mounts.is_empty(): muzzle = muzzle.mounts[barrel % muzzle.mounts.size()]
	var bound_layer := muzzle_layer(weapon, muzzle)
	if not bound_layer.is_empty() and sprites.has(bound_layer):
		var mount_layer: Dictionary = layer_specs[bound_layer]
		if VisualRules.mode(mount_layer) == "mount": apply_mounted_transform(VisualRules.resolve(mount_layer, str(weapon.id)), sprites[bound_layer])
		else: apply_layer_transform(mount_layer, sprites[bound_layer])
		var point: Dictionary = muzzle.get("point", {})
		return sprites[bound_layer].to_global(Vector2(float(point.get("x", 0)), float(point.get("y", 0)))) + Vector2(0, actor.elevation if actor != null else 0)
	ensure_rig_pose()
	var base: Dictionary = rig_rest.get(muzzle.get("bone", "Body"), {})
	var pose: Dictionary = (rig_pose if hierarchical else current_pose).get(muzzle.get("bone", "Body"), {})
	var offset: Dictionary = muzzle.get("offset", {})
	var angle := deg_to_rad(float(base.get("endDirOffset", 0)) + float(base.get("drawDirOffset", 0)) + float(pose.get("dir", 0)))
	var local := Vector2(float(base.get("y", 0)) + float(pose.get("y", 0)), float(base.get("x", 0)) + float(pose.get("x", 0)))
	var lateral := float(offset.get("x", 0)) + (float(muzzle.get("alternatingOffsetX", 0)) if barrel % 2 else 0.0)
	local += Vector2(float(offset.get("y", 0)) - (5.0 if weapon.get("parameters", {}).get("kind", "") == "head_vulcan" else 0.0), lateral).rotated(angle)
	return to_global(local) + Vector2(0, actor.elevation if actor != null else 0)

func layer_visible(layer: Dictionary, vars: Dictionary = {}) -> bool:
	if layer.get("hidden", false): return false
	if layer.get("shieldMounted", false) and not shield_visible: return false
	if actor != null:
		for part in layer.get("requiredParts", []):
			if actor.broken_parts.has(part): return false
	if layer.has("ammoWeapon"):
		var loaded := ammo_loaded(str(layer.ammoWeapon))
		if loaded != (str(layer.get("ammoState","loaded")) == "loaded"):return false
	if vars.is_empty(): vars = visibility_state()
	var ammo_mount: bool = layer.has("ammoWeapon") and layer.get("visibleWhen", {}).has("weaponDisplayIndex")
	if ammo_mount:
		var holstered := layer.visibleWhen.weaponDisplayIndex is Dictionary
		if (str(vars.get("heldWeapon", "")) == str(layer.ammoWeapon)) == holstered:return false
	var visual_mode := VisualRules.mode(layer)
	if visual_mode != "inherit" and not VisualRules.visible(layer, str(vars.get("heldWeapon",""))): return false
	if str(layer.name).contains("Boost") and not boosting: return false
	for key in layer.get("visibleWhen", {}):
		if ammo_mount and key == "weaponDisplayIndex":continue
		if visual_mode != "inherit" and key in ["heldWeapon","weaponDisplayIndex","heldAttacking"]: continue
		var expected = layer.visibleWhen[key]
		var actual = vars.get(key)
		if expected is Array:
			if not actual in expected: return false
		elif expected is Dictionary:
			var excluded = expected.get("not")
			if excluded is Array:
				if actual in excluded: return false
			elif (typeof(actual) == typeof(excluded) or (actual is int or actual is float) and (excluded is int or excluded is float)) and actual == excluded: return false
		elif actual != expected: return false
	return true

func ammo_loaded(weapon_id: String) -> bool:
	if actor == null or actor.arsenal == null:return true
	for index in range(model.weapons.size()):
		if str(model.weapons[index].id)==weapon_id:
			return index < actor.ammo.size() and actor.ammo[index] > 0
	return false

func visibility_state() -> Dictionary:
	var weapon: Dictionary = model.weapons[clampi(weapon_slot, 0, model.weapons.size() - 1)]
	var vars := {"kit": model.kit, "heldWeapon": weapon.id, "heldAttacking": not attack_clip.is_empty() or actor != null and (actor.order_scoped or not actor.clash.is_empty()),
		"weaponDisplayIndex": int(weapon.get("readyDisplayIndex", weapon.get("displayIndex", 0))),
		"shieldVisible": shield_visible, "visorClosed": false, "moving": (moving or actor != null and actor.motor.hover and boosting) and not dead,
		"thrustActive": boosting and not dead, "sustainedThrust": moving and not dead,
		"onLand": actor == null or (actor.elevation <= (8.0 if actor.motor.hover else 1.1) and not actor.submerged and not actor.in_space), "phaseShiftActive": false, "opticalCamouflage": false, "artilleryActive": actor != null and actor.arsenal != null and actor.arsenal.artillery_slot >= 0}
	if not attack_clip.is_empty() or actor != null and (actor.order_scoped or not actor.clash.is_empty()): vars.weaponDisplayIndex = int(weapon.get("displayIndex", vars.weaponDisplayIndex))
	if actor != null and actor.arsenal != null and actor.arsenal.melee_active(): vars.weaponDisplayIndex = int(actor.arsenal.current_stage().get("displayIndex", vars.weaponDisplayIndex))
	vars.ammo_ready = []
	if actor != null and actor.arsenal != null:
		for index in range(actor.ammo.size()):vars.ammo_ready.append(actor.ammo[index]>0)
	return vars

func blend_native(base: Dictionary, action: Dictionary, weight: float, lower_only: bool = false, upper_only: bool = false) -> Dictionary:
	var result := base.duplicate()
	var lower := ["Pelvis", "LeftLeg", "RightLeg", "LeftFoot", "RightFoot"]
	for bone in action:
		if not action[bone] is Dictionary or lower_only and not bone in lower or upper_only and bone in lower: continue
		var value := {}
		for key in ["x", "y", "dir", "height"]: value[key] = lerpf(float(base.get(bone, {}).get(key, 0)), float(action[bone].get(key, 0)), weight)
		result[bone] = value
	return result

func native_sample(samples: Array, progress: float) -> Dictionary:
	var frame := clampf(progress,0,1)*(samples.size()-1)
	var index := int(frame)
	return blend_native(samples[index],samples[mini(index+1,samples.size()-1)],frame-index)

# Original draw gesture applied over the live pose, without baked idle motion.
func switch_pose(base: Dictionary, progress: float) -> Dictionary:
	var u := clampf(progress, 0, 1)
	if u <= 0 or u >= 1: return base
	var reach := minf(1, u / 0.22)
	var draw := sample_curve([[0, 125], [0.16666667, -5], [0.2, 0]], maxf(0, (u - 0.22) / 0.78) * 0.2)
	var degrees := draw * reach * reach * (3 - 2 * reach) * 0.35
	var weight := pow(sin(PI * u), 2)
	var weapon: Dictionary = actor.weapon_data()
	var dual: bool = str(weapon.get("id", "")).contains("Double")
	for step in weapon.get("attack", {}).get("steps", []):
		if "leftArm" in step.get("requiredParts", []): dual = true
	var result := base.duplicate()
	var skeleton: Dictionary = rig_rest
	for side in (["Right", "Left"] if dual else ["Right"]):
		if not skeleton.has(side + "Arm"): continue
		var sign_value := 1.0 if side == "Right" else -1.0
		var turn := degrees * sign_value
		var radians := deg_to_rad(turn)
		var arm: Dictionary = skeleton[side + "Arm"]
		var arm_pose: Dictionary = base.get(side + "Arm", {})
		var pivot := Vector2(float(arm.get("x", 0)) + float(arm_pose.get("x", 0)), float(arm.get("y", 0)) + float(arm_pose.get("y", 0)))
		for bone in [side + "Arm", side + "Weapon", side + "Shoulder"]:
			if not skeleton.has(bone): continue
			var rest: Dictionary = skeleton[bone]
			var value: Dictionary = base.get(bone, {}).duplicate()
			var origin := Vector2(float(rest.get("x", 0)), float(rest.get("y", 0)))
			var local := origin + Vector2(float(value.get("x", 0)), float(value.get("y", 0))) - pivot
			var offset := pivot + local.rotated(-radians) - origin - Vector2(sign_value * weight, 1.5 * weight)
			value.x = offset.x; value.y = offset.y; value.dir = float(value.get("dir", 0)) + turn
			result[bone] = value
	return result

func ensure_rig_pose() -> void:
	if rig_batch_active: return
	if not hierarchical: return
	var key = hash(current_pose)
	if not rig_pose.is_empty() and rig_pose_key == key: return
	rig_pose_key = key
	var world = Rig.worlds(model.unit.skeleton, current_pose, rig_rest, str(current_pose.get("$space", model.unit.get("rig", {}).get("animationSpace", "legacy-model"))) != "local")
	rig_pose = {}
	for id in world:
		var base: Dictionary = rig_rest.get(id, {})
		rig_pose[id] = {"x": float(world[id].x) - float(base.get("x", 0)), "y": float(world[id].y) - float(base.get("y", 0)),
			"dir": Rig.angle(world[id]) - Rig.angle(base), "height": float(world[id].get("height", 0))}
