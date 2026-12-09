extends Node2D
var world: WarBattleWorld
var records: Dictionary = {}
static var blade_cache: Dictionary = {}
static var baked_loaded:=false
static var baked_bounds:Dictionary={}
static var runtime_scans:=0
var had_records:=false
var ribbon: ArrayMesh
var clock := 0.0
var last_draw_clock := -INF
var last_particles_enabled := true
func _ready() -> void:
	if world.headless_worker: visible=false; set_process(false); return
	ribbon=ArrayMesh.new()
	var shader := ShaderMaterial.new(); shader.shader = preload("res://shaders/blade_ribbon.gdshader"); material = shader
	z_index = 350
func bounds(sprite: Sprite2D) -> Dictionary:
	var source_file: String = sprite.texture.get_meta("source_file",sprite.texture.resource_path)
	var key := (source_file if not source_file.is_empty() else str(sprite.texture.get_instance_id())) + ":" + str(sprite.hframes) + ":" + str(sprite.frame)
	if blade_cache.has(key): return blade_cache[key]
	if not baked_loaded:
		baked_loaded=true
		baked_bounds=JSON.parse_string(FileAccess.get_file_as_string("res://data/presentation/blade_bounds.json"))
	var authored_change:=OS.has_feature("editor") and not source_file.is_empty() and FileAccess.get_modified_time(source_file)>FileAccess.get_modified_time("res://data/presentation/blade_bounds.json")
	if baked_bounds.has(key) and not authored_change:
		var entry:Dictionary=baked_bounds[key]
		var baked:Dictionary={}
		if not entry.is_empty():baked={"a":Vector2(entry.a[0],entry.a[1]),"b":Vector2(entry.b[0],entry.b[1]),"color":Color(entry.color[0],entry.color[1],entry.color[2],entry.color[3])}
		blade_cache[key]=baked
		return baked
	runtime_scans+=1
	var texture: Texture2D = load(source_file) if not source_file.is_empty() else sprite.texture
	var source := texture.get_image()
	if source==null:return {}
	if source.is_compressed() and source.decompress()!=OK:return {}
	var width := source.get_width() / sprite.hframes
	var height := source.get_height()
	var first := Vector2(width, height); var last := Vector2(-1, -1)
	var tint := Color(0, 0, 0, 0); var count := 0
	for y in range(height):
		for x in range(width):
			var pixel := source.get_pixel(x + sprite.frame * width, y)
			if pixel.a < 0.4 or maxf(pixel.r, maxf(pixel.g, pixel.b)) < 0.57 or maxf(pixel.r, maxf(pixel.g, pixel.b)) - minf(pixel.r, minf(pixel.g, pixel.b)) < 0.137: continue
			first = first.min(Vector2(x, y)); last = last.max(Vector2(x, y)); tint += pixel; count += 1
	var result := {}
	if count >= 3:
		var middle := (first + last) / 2
		var offset := Vector2(width, height) / 2
		result = {"a": Vector2(middle.x, first.y) - offset, "b": Vector2(middle.x, last.y) - offset, "color": tint / count}
		if last.x - first.x > last.y - first.y: result.a = Vector2(first.x, middle.y) - offset; result.b = Vector2(last.x, middle.y) - offset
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
		if float(weapon.get("damageComponents", {}).get("meleeBeam", 0)) <= 0 and float(weapon.get("damageComponents", {}).get("beam", 0)) <= 0: continue
		actor.visual.update_pose(0)
		actor.visual.last_submit_tick = Engine.get_physics_frames()
		for layer in actor.visual.layers:
			if not ("Weapon" in str(layer.bone) or "Arm" in str(layer.bone)): continue
			var held = layer.get("visibleWhen", {}).get("heldWeapon")
			if held != null and not (weapon.id == held if held is String else weapon.id in held): continue
			if held == null and not "Weapon" in str(layer.bone): continue
			var sprite: Sprite2D = actor.visual.sprites[layer.name]
			if not sprite.visible: continue
			var spec := bounds(sprite)
			if spec.is_empty(): continue
			var key := "%d:%s:%d" % [actor.actor_id, layer.name, actor.arsenal.serial]
			if not records.has(key): records[key] = {"color": spec.color, "samples": []}
			var samples: Array = records[key].samples
			var a := sprite.to_global(spec.a); var b := sprite.to_global(spec.b)
			if samples.is_empty() or a.distance_squared_to(samples[-1].a) + b.distance_squared_to(samples[-1].b) > 1:
				samples.append({"a": a, "b": b, "time": clock})
				if samples.size() > 24: samples.pop_front()
	for key in records.keys():
		var samples: Array = records[key].samples
		while not samples.is_empty() and clock - float(samples[0].time) > 0.34: samples.pop_front()
		if samples.size() < 1: records.erase(key)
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
		for sample in samples:
			var alpha := pow(maxf(0,1-(clock-float(sample.time))/0.34),2)*0.38
			vertices.append(Vector3(sample.a.x,sample.a.y,0));vertices.append(Vector3(sample.b.x,sample.b.y,0))
			colors.append(Color(tint,alpha));colors.append(Color(tint,alpha))
			uvs.append(Vector2(0,0));uvs.append(Vector2(0,1))
		for i in range(samples.size()-1):
			var n := base+i*2
			indices.append_array(PackedInt32Array([n,n+1,n+3,n,n+3,n+2]))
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
