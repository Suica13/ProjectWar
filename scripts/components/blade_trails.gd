extends Node2D
enum Style { BEAM, HEAT, STRIKE, CHARGED }
var world: WarBattleWorld
var records: Dictionary = {}
var ribbons: RefCounted
static var blade_cache: Dictionary = {}
const Bounds := preload("res://scripts/rendering/blade_bounds.gd")
static var runtime_scans:=0
var had_records:=false
var submitted_triangles := 0
var clock := 0.0
var last_draw_clock := -INF
var last_particles_enabled := true
func _ready() -> void:
	if world.headless_worker: visible=false; set_process(false); return
	ribbons = preload("res://scripts/core/battle_backend.gd").create("WarBladeRibbons","--script-ribbons")
	if ribbons != null: ribbons.bind(records)
	Bounds.prepare()
	var shader := ShaderMaterial.new(); shader.shader = preload("res://shaders/blade_ribbon.gdshader"); material = shader
	z_index = 350
static func heat_edge(weapon: Dictionary, texture_name: String):
	# Artwork shared by multiple weapon IDs and armoury aliases.
	if texture_name.ends_with("ZN_HeatSaber.png"): return [-1.5,-24,-1.5,14,"ffab27"]
	if texture_name.ends_with("ZN_HeatSaber_Blue.png"): return [-1.5,-24,-1.5,14,"51bfff"]
	return weapon.get("heatEdge")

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
func step(delta: float, painted_at := -1) -> void:
	if world.headless_worker: return
	clock += delta
	if not Session.settings.particles:
		records.clear();return
	var tick := Engine.get_physics_frames()
	var candidates: PackedInt32Array = world.spatial.native_grid.blade_emitters(painted_at)
	for i in range(1, candidates[0] + 1):
		var actor: WarCombatActor = world.actors[candidates[i]]
		var arsenal := actor.arsenal
		var weapon: Dictionary = arsenal.active_weapons[arsenal.combo_slot]
		var stage: Dictionary = arsenal.current_stage()
		var clip := str(stage.get("clip", ""))
		if clip.begins_with("Common_Push"): continue
		var damage: Dictionary = weapon.get("damageComponents", {})
		var beam := float(damage.get("meleeBeam", 0)) > 0 or float(damage.get("beam", 0)) > 0
		var heat := str(weapon.id).contains("Heat") or weapon.has("heatEdge")
		var sweep := float(stage.get("sweepScale",1.0))
		var charged: bool = stage.get("chargedMelee",false)
		var kick := clip.contains("Kick")
		# Keep short physical strikes out of windup and recovery.
		if not beam:
			var age: float = arsenal.native_kernel.visual_swing_age
			var speed := float(stage.get("meleeSpeed",1.0))
			if age < float(stage.get("hitStart",0.2))-0.115/speed or age > float(stage.get("hitEnd",0.4))+0.035/speed: continue
		var visual := actor.visual
		# When the display pass has sampled this limb, use that exact pose.
		# Intermediate physics samples still need to resolve their own edge.
		if painted_at < 0:
			visual.update_pose(0, true, visual.advanced_at_tick == tick)
			visual.last_submit_tick = tick
		if kick or not beam and not heat:
			_limb_trails(actor, stage, kick)
			continue
		# The binding is stable until the visual is rebuilt. Visibility, frame
		# and painted bounds still come from the live sprite for every sample.
		if not visual.blade_sources.has(weapon.id):
			var sources := {}
			for layer in visual.blade_layers:
				if blade_owner(layer, weapon.id): sources[layer.name] = visual.sprites[layer.name]
			visual.blade_sources[weapon.id] = sources
		var sources: Dictionary = visual.blade_sources[weapon.id]
		for layer_name in sources:
			var sprite: Sprite2D = sources[layer_name]
			if not sprite.visible: continue
			var edge = heat_edge(weapon,visual.layer_specs[layer_name].texture) if heat else weapon.get("heatEdge")
			var spec := {} if edge != null else bounds(sprite)
			var a: Vector2
			var b: Vector2
			var heat_tint := Color("ff7928")
			if edge != null:
				a = Vector2(edge[0],edge[1])
				b = Vector2(edge[2],edge[3])
				if edge.size() > 4: heat_tint = Color(edge[4])
			elif not spec.is_empty():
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
				var life := 0.34 if charged else 0.19
				var profile := Style.CHARGED if charged else Style.BEAM
				_sample_edge(actor, layer_name, curve[0], curve[-1], spec.color, life, curve,profile,sweep)
				if saber.reverse_strip != null:
					curve = saber.trail_curve(true)
					_sample_edge(actor, layer_name + "/reverse", curve[0], curve[-1], spec.color, life, curve,profile,sweep)
				continue
			if heat and a.distance_to(b) < 7:
				b = a + Vector2.DOWN * 8
			var edge_life := 0.34 if charged else (0.21 if heat else 0.24)
			var edge_style := Style.CHARGED if charged else (Style.HEAT if heat else Style.BEAM)
			_sample_edge(actor, layer_name, sprite.to_global(a), sprite.to_global(b),
				heat_tint if heat else spec.color, edge_life, PackedVector2Array(), edge_style, sweep)
	if ribbons != null:
		ribbons.expire(clock)
		return
	for key in records.keys():
		var record: Strip = records[key]
		var expired := maxi(record.samples.size()-(54 if record.profile == Style.CHARGED else 36),0)
		while expired < record.samples.size() and clock-record.samples[expired] > record.life:
			expired += 1
		if expired == record.samples.size(): records.erase(key)
		elif expired > 0: record.trim(expired)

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
	var speed := float(stage.get("meleeSpeed",1.0))
	var phase := smoothstep(strike - 0.115/speed, strike + 0.075/speed, actor.arsenal.native_kernel.visual_swing_age)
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
			_sample_edge(actor, bone, center-span, center+span, Color("c3edff"), 0.16, PackedVector2Array(), Style.STRIKE)
			break

# A sample's geometry is immutable. Only its opacity changes during the
# following 10-21 ticks, so pack the blade curve just once when we capture it.
class Strip:
	var color: Color
	var life: float
	var lifetime_code: float
	var stride: int
	var profile: int
	var weights := PackedFloat32Array()
	var last_a: Vector2
	var last_b: Vector2
	var previous_row := -1
	var samples := PackedFloat64Array()
	var points := PackedVector2Array()

	func _init(tint: Color, duration: float, curve_size: int, kind: int):
		color = tint.lerp(Color.WHITE, 0.08)
		life = duration
		stride = maxi(2, curve_size)
		profile = kind
		# All authored lifetimes are in centiseconds. Keep the clock local
		# to a two-second period so long matches cannot lose float precision.
		lifetime_code = 2.0 * roundf(duration * 100.0)
		# Match the previous mesh's 8-bit vertex tint.
		color.r = floorf(color.r * 255.0) / 255.0
		color.g = floorf(color.g * 255.0) / 255.0
		color.b = floorf(color.b * 255.0) / 255.0

	# Finish the preceding segment once the next real pose is known.
	# Dot test avoids overshooting as the arm reverses at the end of a slash.
	func smooth_bend() -> void:
		var end := samples.size()-1
		if previous_row >= 0 and end >= 2 and end-previous_row == 2:
			var mid := end-1
			for j in stride:
				var a := points[previous_row*stride+j]
				var b := points[end*stride+j]
				var prev := points[(previous_row-1)*stride+j] if previous_row > 0 else a
				var left := a-prev
				var right := b-a
				var offset := Vector2.ZERO
				if left.dot(right)>0 and left.length_squared()>0.01:
					offset = (left.normalized()*right.length()-right)*0.125
				points[mid*stride+j] = (a+b)*0.5+offset
		previous_row = end

	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	# Cache attributes only for samples that survive until a draw. Each
	# vertex keeps its birth time; the shader fades it without a CPU pass.
	func prepare_samples() -> void:
		@warning_ignore("integer_division")
		var start := colors.size() / stride
		if start == samples.size(): return
		colors.resize(samples.size() * stride)
		uvs.resize(colors.size())
		for row in range(start, samples.size()):
			var birth := lifetime_code + minf(1.99999, fmod(samples[row], 2.0))
			var tint := Color(color, weights[row])
			for j in stride:
				var n := row * stride + j
				colors[n] = tint
				uvs[n] = Vector2(birth, 2.0 * profile + float(j)/(stride - 1))

	func trim(count: int) -> void:
		previous_row = maxi(-1,previous_row-count)
		samples = samples.slice(count)
		weights = weights.slice(count)
		points = points.slice(count * stride)
		if not colors.is_empty():
			colors = colors.slice(count * stride)
			uvs = uvs.slice(count * stride)

	# Every strip of the same width is a slice of a longer ribbon. There
	# are only 'stride' possible alignments of the first vertex in the batch.
	static var layouts := {}
	const MAX_VERTICES := 8192
	var cached_base := -1
	var cached_size := -1
	var indices := PackedInt32Array()

	func prepare(base: int) -> void:
		prepare_samples()
		if cached_base == base and cached_size == points.size(): return
		cached_base = base
		cached_size = points.size()
		var alignment := base % stride
		var key := Vector2i(stride, alignment)
		var layout: RibbonLayout = layouts.get(key)
		if layout == null:
			layout = RibbonLayout.new()
			layouts[key] = layout
		@warning_ignore("integer_division")
		var first := base / stride
		if base + cached_size > MAX_VERTICES:
			# Do not keep the allocation for an unusually large batch.
			layout = RibbonLayout.new()
			first = 0
			alignment = base
		var per_row := (stride - 1) * 6
		var start := first * per_row
		layout.extend_to(first + samples.size() - 1, stride, alignment)
		indices = layout.indices.slice(start, start + (samples.size() - 1) * per_row)

class RibbonLayout:
	var indices := PackedInt32Array()
	var rows := 0

	func extend_to(count: int, stride: int, alignment: int) -> void:
		if count <= rows: return
		var at := indices.size()
		indices.resize(count * (stride-1) * 6)
		for i in range(rows, count):
			for j in stride-1:
				var n := alignment + i*stride + j
				indices[at] = n
				indices[at+1] = n+1
				indices[at+2] = n+stride+1
				indices[at+3] = n
				indices[at+4] = n+stride+1
				indices[at+5] = n+stride
				at += 6
		rows = count

func _sample_edge(actor: WarCombatActor, name_key: String, a: Vector2, b: Vector2, tint: Color, life: float, curve := PackedVector2Array(), profile := Style.BEAM, sweep := 1.0) -> void:
	if ribbons != null:
		var extension := (a-actor.global_position)*(sweep-1.0) if sweep != 1.0 else Vector2.ZERO
		ribbons.sample_edge("%d:%s:%d" % [actor.actor_id,name_key,actor.arsenal.serial],clock,a,b,tint,life,curve,profile,extension)
		return
	# Ribbons run from tip to grip. Extend only the outer edge, leaving the
	# weapon sprite and the saber's reusable curve attached to the hand.
	if sweep != 1.0:
		var extension := (a-actor.global_position)*(sweep-1.0)
		a += extension
		if not curve.is_empty():
			curve = curve.duplicate()
			for i in curve.size():
				curve[i] += extension * (1.0-float(i)/(curve.size()-1))
	var key := "%d:%s:%d" % [actor.actor_id, name_key, actor.arsenal.serial]
	var record: Strip = records.get(key)
	var travel := maxf(a.distance_to(record.last_a), b.distance_to(record.last_b)) if record != null else 0.0
	var dt := clock-record.samples[-1] if record != null else 0.0
	# Never connect across a pose discontinuity or an interruption in sampling.
	if record == null or record.stride != maxi(2, curve.size()) or profile != record.profile or dt > 0.1 or travel > 180.0:
		record = Strip.new(tint, life, curve.size(), profile)
		records[key] = record
		record.weights.append(0.0)
	elif travel < 0.75 or dt <= 0:
		return
	else:
		var speed := travel/dt
		var weight := 0.16+0.84*smoothstep(45.0,350.0,speed)
		if travel > 12 and record.previous_row > 0:
			record.weights.append((record.weights[-1]+weight)*0.5)
			record.samples.append(clock-dt*0.5)
			record.points.resize(record.points.size()+record.stride)
		record.weights.append(weight)
	record.last_a = a
	record.last_b = b
	record.samples.append(clock)
	if curve.is_empty():
		record.points.append(a)
		record.points.append(b)
	else:
		record.points.append_array(curve)
	record.smooth_bend()

func _draw() -> void:
	if ribbons != null:
		submitted_triangles = ribbons.draw_batch(get_canvas_item())
		if submitted_triangles > 0: material.set_shader_parameter(&"trail_clock", fmod(clock,2.0))
		return
	var vertices := PackedVector2Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for key in records:
		var record: Strip = records[key]
		if record.samples.size()<2: continue
		record.prepare(vertices.size())
		vertices.append_array(record.points)
		uvs.append_array(record.uvs)
		indices.append_array(record.indices)
		colors.append_array(record.colors)
	# Canvas redraws replace the previous command. Avoid creating a 3D mesh
	# surface and uploading its buffers again for each new set of trail tips.
	@warning_ignore("integer_division")
	submitted_triangles = indices.size() / 3
	if submitted_triangles > 0:
		material.set_shader_parameter(&"trail_clock", fmod(clock, 2.0))
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), indices, vertices, colors, uvs)

func _process(_delta: float) -> void:
	var enabled:=bool(Session.settings.particles)
	var content:bool=enabled and not records.is_empty()
	if (content or had_records) and last_draw_clock!=clock or last_particles_enabled!=enabled:
		last_draw_clock=clock;last_particles_enabled=enabled;queue_redraw()
	had_records=content
