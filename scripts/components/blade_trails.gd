extends Node2D
var world: WarBattleWorld
var records: Dictionary = {}
static var blade_cache: Dictionary = {}
const Bounds := preload("res://scripts/rendering/blade_bounds.gd")
static var runtime_scans:=0
var had_records:=false
var ribbon: ArrayMesh
var clock := 0.0
var last_draw_clock := -INF
var last_particles_enabled := true
func _ready() -> void:
	if world.headless_worker: visible=false; set_process(false); return
	Bounds.prepare()
	ribbon=ArrayMesh.new()
	var shader := ShaderMaterial.new(); shader.shader = preload("res://shaders/blade_ribbon.gdshader"); material = shader
	z_index = 350
func bounds(sprite: Sprite2D) -> Dictionary:
	if sprite.texture.has_meta(&"painted_blade_bounds"):
		var prepared: Dictionary = sprite.texture.get_meta(&"painted_blade_bounds")
		if prepared.has(sprite.hframes): return prepared[sprite.hframes][sprite.frame]
	var source_file: String = sprite.texture.get_meta("source_file",sprite.texture.resource_path)
	var key := (source_file if not source_file.is_empty() else str(sprite.texture.get_instance_id())) + ":" + str(sprite.hframes) + ":" + str(sprite.frame)
	if blade_cache.has(key): return blade_cache[key]
	Bounds.prepare()
	var authored_change:=OS.has_feature("editor") and not source_file.is_empty() and FileAccess.get_modified_time(source_file)>FileAccess.get_modified_time(Bounds.FILE)
	if Bounds.entries.has(key) and not authored_change:
		var entry:Dictionary=Bounds.entries[key]
		var baked:Dictionary={}
		if not entry.is_empty():baked={"a":Vector2(entry.a[0],entry.a[1]),"b":Vector2(entry.b[0],entry.b[1]),"color":Color(entry.color[0],entry.color[1],entry.color[2],entry.color[3])}
		blade_cache[key]=baked
		return baked
	runtime_scans+=1
	var texture: Texture2D = preload("res://scripts/rendering/energy_saber.gd").source_texture(source_file) if not source_file.is_empty() else sprite.texture
	var source := texture.get_image()
	if source==null:return {}
	if source.is_compressed() and source.decompress()!=OK:return {}
	var result := Bounds.scan(source, sprite.hframes, sprite.frame)
	blade_cache[key] = result
	return result
func step(delta: float) -> void:
	if world.headless_worker: return
	clock += delta
	if not Session.settings.particles:
		records.clear();return
	for actor in world.actors:
		if not actor.presentation_active or actor.hp <= 0 or not actor.arsenal.melee_active(): continue
		var weapon: Dictionary = actor.weapon_data(actor.arsenal.combo_slot)
		var stage: Dictionary = actor.arsenal.current_stage()
		var clip := str(stage.get("clip", ""))
		if clip.begins_with("Common_Push"): continue
		var damage: Dictionary = weapon.get("damageComponents", {})
		var beam := float(damage.get("meleeBeam", 0)) > 0 or float(damage.get("beam", 0)) > 0
		var heat := str(weapon.id).contains("Heat")
		var kick := clip.contains("Kick")
		# Keep short physical strikes out of windup and recovery.
		if not beam and (actor.arsenal.combo_age < float(stage.get("hitStart",0.2))-0.115 or actor.arsenal.combo_age > float(stage.get("hitEnd",0.4))+0.035): continue
		actor.visual.update_pose(0)
		actor.visual.last_submit_tick = Engine.get_physics_frames()
		if kick or not beam and not heat:
			_limb_trails(actor, stage, kick)
			continue
		# The binding is stable until the visual is rebuilt. Visibility, frame
		# and painted bounds still come from the live sprite for every sample.
		var visual := actor.visual
		if not visual.blade_sources.has(weapon.id):
			var sources := {}
			for layer in visual.blade_layers:
				if blade_owner(layer, weapon.id): sources[layer.name] = visual.sprites[layer.name]
			visual.blade_sources[weapon.id] = sources
		var sources: Dictionary = visual.blade_sources[weapon.id]
		for layer_name in sources:
			var sprite: Sprite2D = sources[layer_name]
			if not sprite.visible: continue
			var spec := bounds(sprite)
			var a: Vector2
			var b: Vector2
			if not spec.is_empty():
				a = spec.a
				b = spec.b
			elif heat:
				# Unlit metal textures have no emissive pixels.
				var rect := sprite.get_rect()
				a = Vector2(rect.get_center().x, rect.position.y)
				b = a + Vector2.DOWN * rect.size.y * 0.48
			else:
				continue
			var saber = visual.energy_sabers.get(layer_name)
			if saber != null:
				if saber.shape.x < 0.06: continue
				var curve: PackedVector2Array = saber.trail_curve()
				_sample_edge(actor, layer_name, curve[0], curve[-1], spec.color, 0.16, curve)
				continue
			if heat and a.distance_to(b) < 7:
				b = a + Vector2.DOWN * 8
			_sample_edge(actor, layer_name, sprite.to_global(a), sprite.to_global(b),
				Color("ff7928") if heat else spec.color, 0.23 if heat else 0.34)
	for key in records.keys():
		var samples: Array = records[key].samples
		while not samples.is_empty() and clock - float(samples[0].time) > float(records[key].life): samples.pop_front()
		if samples.size() < 1: records.erase(key)
# A WeaponRoot can carry a stored gun or shield. Only sample layers explicitly
# bound to the attacking weapon, before looking at any painted pixels.
static func blade_owner(layer: Dictionary, weapon_id: String) -> bool:
	var conditions: Dictionary = layer.get("visibleWhen", {})
	if layer.has("shieldHitbox") or conditions.has("shieldVisible") or "NotUsing" in str(layer.name): return false
	var held = conditions.get("heldWeapon")
	if held != null: return weapon_id == held if held is String else weapon_id in held
	var rule: Dictionary = layer.get("weaponVisual", {})
	if not rule.is_empty(): return preload("res://scripts/core/weapon_visual_rules.gd").held(rule, weapon_id)
	return weapon_id in layer.get("equipmentOwners", [])

func _limb_trails(actor: WarCombatActor, stage: Dictionary, kick: bool) -> void:
	var effects: Array = stage.get("swingEffects", [])
	var left := effects.is_empty() and "_L" in str(stage.get("clip", ""))
	var right := false
	for effect in effects:
		var code := str(effect).trim_suffix("_S")
		left = left or code.ends_with("_L")
		right = right or code.ends_with("_R")
	right = right or not left
	var strike := float(stage.get("hitStart", 0.2))
	var phase := smoothstep(strike - 0.115, strike + 0.075, actor.arsenal.combo_age)
	for side in ["Right", "Left"]:
		if not (right if side == "Right" else left): continue
		var bone: String = side + ("Foot" if kick else "Arm")
		if not actor.visual.strike_limbs.has(bone): continue
		for sprite: Sprite2D in actor.visual.strike_limbs[bone]:
			if not sprite.visible: continue
			var rect := sprite.get_rect()
			# For held kick poses, sweep around the foot over the impact window.
			var length := rect.size.y * sprite.global_transform.y.length()
			var turn := (1.0 if side == "Right" else -1.0) * lerpf(1.24, -0.24, phase)
			var radial := Vector2.from_angle(actor.facing + turn)
			var center := sprite.to_global(rect.get_center()) + radial * length * 0.44
			var span := radial * (12.0 if kick else 9.0)
			_sample_edge(actor, bone, center-span, center+span, Color("c3edff"), 0.20)
			break

func _sample_edge(actor: WarCombatActor, name_key: String, a: Vector2, b: Vector2, tint: Color, life: float, curve := PackedVector2Array()) -> void:
	var key := "%d:%s:%d" % [actor.actor_id, name_key, actor.arsenal.serial]
	if not records.has(key): records[key] = {"color": tint, "life": life, "samples": []}
	var samples: Array = records[key].samples
	if samples.is_empty() or a.distance_squared_to(samples[-1].a) + b.distance_squared_to(samples[-1].b) > 1:
		var sample := {"a": a, "b": b, "time": clock}
		if not curve.is_empty(): sample.curve = curve
		samples.append(sample)
		if samples.size() > 24: samples.pop_front()

func _draw() -> void:
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for record in records.values():
		var samples: Array = record.samples
		if samples.size()<2: continue
		var base := vertices.size()
		var tint: Color = record.color.lerp(Color.WHITE,0.08)
		var life := float(record.life)
		var physical := 1.0 if life < 0.3 else 0.0
		var curved: bool = samples[0].has("curve")
		var stride: int = samples[0].curve.size() if curved else 2
		if curved: physical = 0.0
		var strength := 0.14 if curved else (0.38 if life > 0.3 else 0.6)
		for sample in samples:
			var fade := maxf(0,1-(clock-float(sample.time))/life)
			var alpha := fade * fade * strength
			if curved:
				for j in stride:
					var p: Vector2 = sample.curve[j]
					vertices.append(Vector3(p.x, p.y, 0))
					colors.append(Color(tint, alpha))
					uvs.append(Vector2(0, float(j) / (stride - 1)))
				continue
			vertices.append(Vector3(sample.a.x,sample.a.y,0));vertices.append(Vector3(sample.b.x,sample.b.y,0))
			colors.append(Color(tint,alpha));colors.append(Color(tint,alpha))
			uvs.append(Vector2(physical,0));uvs.append(Vector2(physical,1))
		for i in range(samples.size()-1):
			for j in stride - 1:
				var n := base + i * stride + j
				indices.append(n); indices.append(n+1); indices.append(n+stride+1)
				indices.append(n); indices.append(n+stride+1); indices.append(n+stride)
	ribbon.clear_surfaces()
	if vertices.is_empty(): return
	var arrays := [];arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices;arrays[Mesh.ARRAY_COLOR]=colors;arrays[Mesh.ARRAY_TEX_UV]=uvs;arrays[Mesh.ARRAY_INDEX]=indices
	ribbon.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	draw_mesh(ribbon,null)

func _process(_delta: float) -> void:
	var enabled:=bool(Session.settings.particles)
	var content:bool=enabled and not records.is_empty()
	if (content or had_records) and last_draw_clock!=clock or last_particles_enabled!=enabled:
		last_draw_clock=clock;last_particles_enabled=enabled;queue_redraw()
	had_records=content
