extends Node2D
var world
var records: Dictionary = {}
var blade_cache: Dictionary = {}
var clock := 0.0
func _ready() -> void:
	var additive := CanvasItemMaterial.new(); additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD; material = additive
	z_index = 350
func bounds(sprite: Sprite2D) -> Dictionary:
	var key := sprite.texture.resource_path + ":" + str(sprite.hframes) + ":" + str(sprite.frame)
	if blade_cache.has(key): return blade_cache[key]
	var source := sprite.texture.get_image()
	if source.is_compressed(): source.decompress()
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
	clock += delta
	if not Session.settings.particles:
		records.clear(); queue_redraw(); return
	for actor in world.actors:
		if not actor.presentation_active or actor.hp <= 0 or not actor.arsenal.melee_active(): continue
		var weapon: Dictionary = actor.weapon_data(actor.arsenal.combo_slot)
		if float(weapon.get("damageComponents", {}).get("meleeBeam", 0)) <= 0 and float(weapon.get("damageComponents", {}).get("beam", 0)) <= 0: continue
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
		while not samples.is_empty() and clock - float(samples[0].time) > 0.28: samples.pop_front()
		if samples.size() < 1: records.erase(key)
	queue_redraw()
func _draw() -> void:
	for record in records.values():
		var samples: Array = record.samples
		for index in range(1, samples.size()):
			var previous: Dictionary = samples[index - 1]; var current: Dictionary = samples[index]
			var before := pow(maxf(0, 1 - (clock-float(previous.time))/0.28),2)*0.3
			var after := pow(maxf(0, 1 - (clock-float(current.time))/0.28),2)*0.3
			for band in range(12):
				var u := band/12.0; var v := (band+1)/12.0
				var points := PackedVector2Array([Vector2(previous.a).lerp(previous.b,u),Vector2(previous.a).lerp(previous.b,v),Vector2(current.a).lerp(current.b,v),Vector2(current.a).lerp(current.b,u)])
				if absf((points[1]-points[0]).cross(points[3]-points[0])) < 0.001: continue
				var tint: Color = record.color.lerp(Color.WHITE,0.3)
				var colors := PackedColorArray([Color(tint,before*sin(PI*u)),Color(tint,before*sin(PI*v)),Color(tint,after*sin(PI*v)),Color(tint,after*sin(PI*u))])
				draw_primitive(PackedVector2Array([points[0],points[1],points[2]]),PackedColorArray([colors[0],colors[1],colors[2]]),PackedVector2Array())
				draw_primitive(PackedVector2Array([points[0],points[2],points[3]]),PackedColorArray([colors[0],colors[2],colors[3]]),PackedVector2Array())
