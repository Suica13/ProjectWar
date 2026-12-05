extends Node2D

static var pose_cache: Dictionary = {}
var layers: Array = []
var sprites: Dictionary = {}
var layer_specs: Dictionary = {}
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
var actor
var current_pose: Dictionary = {}
var state_clip := ""
var attack_rate := 1.0

func _ready() -> void:
	if model.is_empty(): model = Catalog.model({"unit": "RGM_79", "kit": "beam_spray"})
	build_model()

func build_model() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	layers.clear()
	sprites.clear(); layer_specs.clear()
	scale = Vector2.ONE * 2.6
	for layer in model.unit.layers:
		var sprite := Sprite2D.new()
		var file: String = model.unit.materials.textures.get(layer.texture, "")
		if file.is_empty(): continue
		sprite.texture = load(file)
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.name = str(layer.name).validate_node_name()
		sprite.hframes = int(layer.get("frames", 1))
		sprite.z_index = int(float(layer.order) * 10)
		sprite.modulate.a = float(layer.get("alpha", 1.0))
		add_child(sprite)
		sprites[layer.name] = sprite
		layers.append(layer); layer_specs[layer.name] = layer
	update_pose(0.0)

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
	var clip: Dictionary = model.unit.get("animationOverrides", {}).get(clip_name, model.animations.get(clip_name, {}))
	if clip.is_empty():
		return {}
	var t := fmod(time, float(clip.duration)) if loop else minf(time, float(clip.duration))
	var frame := roundi(t * 60.0)
	var cache_key: String = model.unit.id + ":" + model.kit + (":transformed:" if actor != null and actor.abilities != null and actor.abilities.transformed else ":base:") + clip_name + ":" + str(frame)
	if pose_cache.has(cache_key):
		return pose_cache[cache_key]
	t = float(frame) / 60.0
	var result := {}
	for bone in clip.get("curves", {}):
		result[bone] = {}
		for field in clip.curves[bone]:
			result[bone][field] = sample_curve(clip.curves[bone][field], t)
	pose_cache[cache_key] = result
	return result

func update_pose(delta: float, apply_sprites: bool = true) -> void:
	clock += delta
	var clip := "Common_Idle"
	var hover: bool = actor != null and actor.abilities != null and actor.abilities.has_passive("hover_movement")
	if boosting or moving and hover or actor != null and actor.elevation > 2:
		clip = "OnMovingReversing" if actor != null and actor.velocity.dot(Vector2.from_angle(actor.facing)) < -1 and model.animations.has("OnMovingReversing") else "OnMoving"
	elif guarding:
		clip = "Guard"
	elif moving:
		clip = "OnMovingWalk"
	if not state_clip.is_empty(): clip = state_clip
	if dead:
		clip = "Common_Dead"
	var pose := pose_for(clip, clock, not dead)
	if not attack_clip.is_empty() and not dead:
		attack_time += delta * attack_rate
		if actor != null and actor.arsenal != null and actor.arsenal.melee_active():
			var stage: Dictionary = actor.arsenal.current_stage()
			var age: float = actor.arsenal.combo_age
			var hit_start := float(stage.get("hitStart", 0.2))
			var windup := float(stage.get("sourceWindup", hit_start))
			attack_time = windup * age / maxf(0.001, hit_start) if age < hit_start else windup + (age - hit_start) * float(stage.get("playbackRate", 1))
		pose = pose_for(attack_clip, attack_time, false).duplicate()
		if moving and not (actor != null and actor.arsenal != null and actor.arsenal.melee_active()):
			var legs := pose_for("OnMovingWalk", clock)
			for bone in ["LeftFoot", "RightFoot", "LeftLeg", "RightLeg"]:
				pose[bone] = legs.get(bone, {})
		if attack_time >= float(model.animations.get(attack_clip, {}).get("duration", 0.5)) and not (actor != null and actor.arsenal != null and actor.arsenal.melee_active()):
			attack_clip = ""
	if actor != null and actor.arsenal != null and not dead and actor.stun_remaining <= 0:
		var native: Dictionary = model.unit.get("godotMotion", {})
		if moving and guarding:
			pose = pose.duplicate()
			var legs := pose_for("OnMoving" if boosting or hover else "OnMovingWalk", clock)
			for bone in ["Pelvis", "LeftFoot", "RightFoot", "LeftLeg", "RightLeg"]: pose[bone] = legs.get(bone, {})
		if moving and (boosting or hover) and absf(actor.velocity.normalized().dot(Vector2.from_angle(actor.facing))) < 0.707:
			var side := "right" if actor.velocity.dot(Vector2.from_angle(actor.facing).orthogonal()) >= 0 else "left"
			if native.has(side): pose = blend_native(pose, native[side], minf(1, actor.motor.boost_age / 0.12), actor.arsenal.attacking() or guarding or actor.reload_remaining > 0)
		if actor.slot < actor.arsenal.reloads.size() and actor.arsenal.reloads[actor.slot] > 0 and native.has("reload"):
			var total := float(actor.weapon_data().tuning.get("reload", 1))
			var sample := native_sample(native.reload,1 - actor.arsenal.reloads[actor.slot] / maxf(0.01,total))
			pose = blend_native(pose, sample, 1, false, true)
		elif actor.arsenal.switch_remaining > 0 and actor.weapon_data().get("switchAnimation", true) and native.has("switch"):
			var total := float(actor.weapon_data().tuning.get("switchTime", 0.2))
			var sample := native_sample(native.switch,1 - actor.arsenal.switch_remaining / maxf(0.01,total))
			pose = blend_native(pose, sample, 1, false, true)
	if actor != null and actor.abilities != null and not actor.abilities.active.is_empty() and not dead and actor.stun_remaining <= 0 and not actor.arsenal.attacking() and not guarding:
		var system_clip: Dictionary = model.animations.get("Common_System_A",{})
		if actor.abilities.age < float(system_clip.get("duration",0)): pose = pose_for("Common_System_A",actor.abilities.age,false)
	current_pose = pose
	if actor != null and not actor.turret_angles.is_empty():
		pose = pose.duplicate()
		for bone in actor.turret_angles:
			pose[bone] = {"dir": rad_to_deg(actor.turret_angles[bone]) - float(model.unit.skeleton.get(bone, {}).get("endDirOffset", 0))}
		current_pose = pose
	if not apply_sprites: return
	var visible_state := visibility_state()
	var active_weapon: Dictionary = model.weapons[clampi(weapon_slot, 0, model.weapons.size() - 1)]
	for layer in layers:
		var sprite: Sprite2D = sprites[layer.name]
		sprite.visible = layer_visible(layer, visible_state)
		if not sprite.visible:
			continue
		var texture_key: String = active_weapon.get("attackTextures", {}).get(layer.name, layer.texture) if not attack_clip.is_empty() else str(layer.texture)
		var texture_path: String = model.unit.materials.textures.get(texture_key, "")
		if not texture_path.is_empty() and sprite.texture.resource_path != texture_path: sprite.texture = load(texture_path)
		apply_layer_transform(layer, sprite)

func apply_layer_transform(layer: Dictionary, sprite: Sprite2D) -> void:
	var base: Dictionary = model.unit.skeleton.get(layer.bone, {})
	var p: Dictionary = current_pose.get(layer.bone, {})
	var x := float(base.get("x", 0)) + float(p.get("x", 0))
	var y := float(base.get("y", 0)) + float(p.get("y", 0))
	var angle := deg_to_rad(float(base.get("endDirOffset", 0)) + float(base.get("drawDirOffset", 0)) + float(p.get("dir", 0)))
	var offset: Dictionary = layer.get("offset", {})
	sprite.position = Vector2(y, x) + Vector2(float(offset.get("y", 0)), float(offset.get("x", 0))).rotated(angle)
	sprite.position.y -= float(layer.get("height", 0)) + float(p.get("height", 0))
	sprite.rotation = angle + PI / 2 + deg_to_rad(float(layer.get("rotation", 0)))
	sprite.scale = Vector2(float(layer.get("scaleX", 1)), float(layer.get("scaleY", 1))) * float(layer.get("scale", 1))
	sprite.frame = int(clock * float(layer.frameFps)) % sprite.hframes if layer.has("frameFps") else int(layer.get("frame", 0))

func play_attack(clip: String) -> void:
	attack_clip = clip
	attack_time = 0.0

func muzzle_position(index: int = -1, barrel: int = 0) -> Vector2:
	if index < 0: index = weapon_slot
	var weapon: Dictionary = model.weapons[clampi(index, 0, model.weapons.size() - 1)]
	var muzzle: Dictionary = weapon.get("muzzle", {"bone": "Body", "offset": {"x": 0, "y": 0}})
	if muzzle.has("mounts") and not muzzle.mounts.is_empty(): muzzle = muzzle.mounts[barrel % muzzle.mounts.size()]
	if muzzle.has("layer") and sprites.has(muzzle.layer):
		apply_layer_transform(layer_specs[muzzle.layer], sprites[muzzle.layer])
		var point: Dictionary = muzzle.get("point", {})
		return sprites[muzzle.layer].to_global(Vector2(float(point.get("x", 0)), float(point.get("y", 0)))) + Vector2(0, actor.elevation if actor != null else 0)
	var base: Dictionary = model.unit.skeleton.get(muzzle.get("bone", "Body"), {})
	var pose: Dictionary = current_pose.get(muzzle.get("bone", "Body"), {})
	var offset: Dictionary = muzzle.get("offset", {})
	var angle := deg_to_rad(float(base.get("endDirOffset", 0)) + float(base.get("drawDirOffset", 0)) + float(pose.get("dir", 0)))
	var local := Vector2(float(base.get("y", 0)) + float(pose.get("y", 0)), float(base.get("x", 0)) + float(pose.get("x", 0)))
	var lateral := float(offset.get("x", 0)) + (float(muzzle.get("alternatingOffsetX", 0)) if barrel % 2 else 0.0)
	local += Vector2(float(offset.get("y", 0)), lateral).rotated(angle)
	return to_global(local) + Vector2(0, actor.elevation if actor != null else 0)

func layer_visible(layer: Dictionary, vars: Dictionary = {}) -> bool:
	if layer.get("hidden", false): return false
	if layer.get("shieldMounted", false) and not shield_visible: return false
	if actor != null:
		for part in layer.get("requiredParts", []):
			if actor.broken_parts.has(part): return false
	if vars.is_empty(): vars = visibility_state()
	if str(layer.name).contains("Boost") and not boosting: return false
	for key in layer.get("visibleWhen", {}):
		var expected = layer.visibleWhen[key]
		var actual = vars.get(key)
		if expected is Array:
			if not actual in expected: return false
		elif expected is Dictionary:
			var excluded = expected.get("not")
			if excluded is Array:
				if actual in excluded: return false
			elif typeof(actual) == typeof(excluded) and actual == excluded: return false
		elif actual != expected: return false
	return true

func visibility_state() -> Dictionary:
	var weapon: Dictionary = model.weapons[clampi(weapon_slot, 0, model.weapons.size() - 1)]
	var vars := {"kit": model.kit, "heldWeapon": weapon.id, "heldAttacking": not attack_clip.is_empty(),
		"weaponDisplayIndex": int(weapon.get("readyDisplayIndex", weapon.get("displayIndex", 0))),
		"shieldVisible": shield_visible, "visorClosed": false, "moving": moving and not dead,
		"thrustActive": boosting and not dead, "sustainedThrust": moving and not dead,
		"onLand": actor == null or actor.elevation <= 1.1, "phaseShiftActive": false, "opticalCamouflage": false, "artilleryActive": false}
	if not attack_clip.is_empty(): vars.weaponDisplayIndex = int(weapon.get("displayIndex", vars.weaponDisplayIndex))
	if actor != null and actor.arsenal != null and actor.arsenal.melee_active(): vars.weaponDisplayIndex = int(actor.arsenal.current_stage().get("displayIndex", vars.weaponDisplayIndex))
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
