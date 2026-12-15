extends "res://scripts/ui/unit_preview.gd"

signal picked(layer: String, path: String, hex: String)
signal zoom_changed(percent: int)
var blink: Tween
var tracking_tap := false
var start := Vector2.ZERO
var fingers := {}
var cancelled := false
var hidden_parts := {}
var visible_layers := {}
var keys := {}
var overlay := Control.new()
var contours := PackedVector2Array()
var flash_timer := Timer.new()

func _ready() -> void:
	super()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.draw.connect(func():
		if not contours.is_empty(): overlay.draw_multiline(contours, Color("89fbff"), 1.5))
	add_child(flash_timer)
	flash_timer.one_shot = true
	flash_timer.timeout.connect(clear_flash)
	capture_layers()

func capture_layers():
	visible_layers.clear()
	for id in visual.sprites:
		var sprite: Sprite2D = visual.sprites[id]
		visible_layers[id] = sprite.visible
	apply_hidden()

func key_for(id: String) -> String:
	var path := str(visual.last_texture_paths.get(id, ""))
	return keys.get(PaintRules.part_key(path,id), path)

func apply_hidden():
	for id in visible_layers:
		visual.sprites[id].visible = visible_layers[id] and not hidden_parts.has(key_for(id))
	clear_flash()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func fit() -> void:
	if not visual or size.x < 1 or size.y < 1: return
	super()
	var bounds := Rect2()
	var first := true
	for id in visual.sprites:
		var sprite: Sprite2D = visual.sprites[id]
		if not visible_layers.get(id,sprite.visible) or not sprite.texture: continue
		var rect := sprite.get_rect()
		var img := PaintRules.original(visual.last_texture_paths[id])
		if img and sprite.hframes == 1:
			var used := img.get_used_rect()
			if not used.has_area(): continue
			rect = Rect2(rect.position + Vector2(used.position), Vector2(used.size))
		for p in [rect.position, rect.end, Vector2(rect.end.x,rect.position.y), Vector2(rect.position.x,rect.end.y)]:
			var v: Vector2 = (sprite.transform * p).rotated(visual.rotation)
			if first: bounds = Rect2(v,Vector2.ZERO); first = false
			else: bounds = bounds.expand(v)
	# Keep the rig origin fixed even when equipment makes the silhouette asymmetric.
	var extent := bounds.position.abs().max(bounds.end.abs()).max(Vector2.ONE)
	var factor := minf(size.x/extent.x,size.y/extent.y) * 0.33 * preview_zoom
	visual.scale = Vector2.ONE * factor
	visual.position = size/2
	zoom_changed.emit(roundi(preview_zoom * 100))
	clear_flash()

func clear_flash():
	if blink: blink.kill()
	overlay.modulate.a = 1.0
	contours.clear()
	overlay.queue_redraw()

func zoom_to(value: float):
	preview_zoom = clampf(value,0.25,8)
	fit()

func reset_view():
	zoom_to(1.0)

func hit(point: Vector2) -> Dictionary:
	var best := {}
	var highest := -100000
	for id in visual.sprites:
		var sprite: Sprite2D = visual.sprites[id]
		if not sprite.visible or not sprite.texture or sprite.modulate.a <= 0: continue
		var order := sprite.z_index * 10000 + sprite.get_index()
		if order <= highest: continue
		var rect := sprite.get_rect()
		var local := sprite.to_local(point)
		if not rect.has_point(local): continue
		var uv := (local - rect.position) / rect.size
		if sprite.flip_h: uv.x = 1 - uv.x
		if sprite.flip_v: uv.y = 1 - uv.y
		var path := str(visual.last_texture_paths[id])
		var img := PaintRules.original(path)
		var pixel := Vector2i((uv + Vector2(sprite.frame_coords)) * rect.size).clamp(Vector2i.ZERO,img.get_size()-Vector2i.ONE)
		var c := img.get_pixelv(pixel)
		if c.a <= 0: continue
		highest = order
		best = {"layer":id,"path":path,"hex":c.to_html(false),"key":key_for(id)}
	return best

func flash(targets: Dictionary, colors: Array):
	clear_flash()
	for id in visual.sprites:
		var sprite: Sprite2D = visual.sprites[id]
		if not sprite.visible or not targets.has(key_for(id)): continue
		var index: Dictionary = PaintRules.pixels.get(visual.last_texture_paths[id],{})
		var cells := {}
		for hex in colors:
			for pixel in index.get(hex,[]): cells[pixel] = true
		var rect := sprite.get_rect()
		for pixel in cells:
			var pos := Vector2(pixel) - Vector2(sprite.frame_coords)*rect.size
			if not Rect2(Vector2.ZERO,rect.size).has_point(pos): continue
			var base := rect.position+pos
			var corners := [base,base+Vector2.RIGHT,base+Vector2.ONE,base+Vector2.DOWN]
			for i in 4:
				if cells.has(pixel+[Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT][i]): continue
				contours.append(sprite.to_global(corners[i]))
				contours.append(sprite.to_global(corners[(i+1)%4]))
	overlay.queue_redraw()
	if not contours.is_empty():
		blink = create_tween().set_loops(2)
		blink.tween_property(overlay,"modulate:a",0.12,0.24)
		blink.tween_property(overlay,"modulate:a",1.0,0.18)
	flash_timer.start(1.0)

func cancel_input():
	fingers.clear()
	cancelled = true
	tracking_tap = false

func _gui_input(event):
	if event.device == InputEvent.DEVICE_ID_EMULATION: return
	if event is InputEventMouse and not fingers.is_empty(): return
	if event is InputEventScreenTouch:
		if event.pressed:
			fingers[event.index] = event.position
			if fingers.size() == 1: begin(event.position)
			else: cancelled = true
		else:
			fingers.erase(event.index)
			if event.canceled: cancelled = true
			if fingers.is_empty(): finish(event.position)
	elif event is InputEventScreenDrag:
		if not fingers.has(event.index): return
		var old := fingers.values()
		fingers[event.index] = event.position
		var now := fingers.values()
		if now.size() == 2:
			var dist: float = old[0].distance_to(old[1])
			if dist > 0: zoom_to(preview_zoom * now[0].distance_to(now[1])/dist)
		elif now.size() == 1: motion(event.position)
	elif event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_MIDDLE]:
			if event.pressed:
				begin(event.position)
				if event.button_index == MOUSE_BUTTON_MIDDLE: cancelled = true
			else: finish(event.position)
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			zoom_to(preview_zoom * (1.15 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1/1.15))
	elif event is InputEventMouseMotion and tracking_tap: motion(event.position)
	accept_event()

func begin(point: Vector2):
	tracking_tap = true
	start = point
	cancelled = false

func motion(point: Vector2):
	if point.distance_to(start) > 7: cancelled = true

func finish(point: Vector2):
	if tracking_tap and not cancelled and point.distance_to(start) <= 7 and Rect2(Vector2.ZERO,size).has_point(point):
		var result := hit(point)
		if not result.is_empty(): picked.emit(result.layer,result.path,result.hex)
	tracking_tap = false
