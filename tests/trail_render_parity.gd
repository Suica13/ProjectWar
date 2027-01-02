extends SceneTree
## Run with a real renderer. Compare repeated reuse, in-order transparency,
## switching between textured and line segments, culling and reset.

# Independent, uncached painter for comparing actual pixels. The gameplay
# buffer uses indexed styles and a fixed pool, this fixture uses a flat list.
class ReferenceTrails:
	var records: Array = []
	func emit(start: Vector2, end: Vector2, style: Dictionary) -> void:
		if records.size() < 1600 and start.distance_squared_to(end) >= 0.1:
			records.append([start, end, style, style.lifetime])
	func step(delta: float) -> void:
		for row in records: row[3] -= delta
		records = records.filter(func(row): return row[3] > 0)
	func clear() -> void: records.clear()
	func size() -> int: return records.size()
	func paint(canvas, bounds: Rect2) -> void:
		for row in records:
			var start: Vector2 = row[0]
			var end: Vector2 = row[1]
			var style: Dictionary = row[2]
			if not bounds.intersects(Rect2(start,Vector2.ZERO).expand(end).grow(1)): continue
			var alpha: float = style.alpha * row[3] / style.lifetime
			if not style.has("texture"):
				canvas.draw_set_transform(Vector2.ZERO)
				canvas.draw_line(start,end,Color(0.85,0.9,0.75,alpha),2.0,true)
			else:
				canvas.draw_set_transform(start,(end-start).angle())
				var rect := Rect2(0,-style.width/2.0,start.distance_to(end),style.width)
				canvas.draw_texture_rect(canvas.texture(style.texture),rect,false,Color(1,1,1,alpha))

class TrailCanvas extends Node2D:
	var buffer: RefCounted
	var clip := Rect2(20, 10, 300, 160)
	var textures := {}
	func texture(file: String) -> Texture2D:
		if not textures.has(file): textures[file] = load(file)
		return textures[file]
	func _draw() -> void:
		buffer.paint(self, clip)

# Compare the direct resident path with the original seven-vector stream.
# Drop a slot mid-run and immediately reuse it without art. A stale sprite
# would both consume the barrier and paint an extra round.
class RoundCanvas extends Node2D:
	const Backend = preload("res://scripts/core/battle_backend.gd")
	const SHEET = preload("res://assets/projectiles/MG_1.png")
	const SUN = Vector2(-0.25,-1)
	const CLIP = Rect2(20,10,300,160)
	var trails: RefCounted = Backend.required("WarTrailBuffer")
	var query: RefCounted = Backend.required("WarProjectileQuery")
	var stream := PackedVector2Array()
	var direct := false
	var stop := -1
	var reused := -1
	var dropped := -1

	func prepare() -> void:
		var order := PackedInt32Array()
		for i in 66:
			var pos := Vector2(27 + (i%8)*37,22+(i>>3)*19)
			if i == 65: pos.x = -150.0
			var direction := Vector2.RIGHT if i%2 == 0 else Vector2.DOWN
			var height := -7.0 if i%3 == 0 else 5.0
			var space := i%4 == 0
			var point := pos + direction * 5.0 * 2.6 - Vector2(0,height)
			var muzzle := point - direction * 2 if i%5 == 0 else Vector2.INF
			var size := Vector2(4,29.6)
			var tracer := 0.0 if i%2 == 0 else 12.0
			var row: int = query.seed_flight(pos,direction,600,1,600,null,0,0,height,space,true,false,-1,height,0,Vector2.INF,0.0,false)
			query.bind_sprite(row,size,muzzle,5.0,0,0,82,0.875,tracer,i%5 != 1)
			order.append(row)
			if i == 20:
				dropped = row
				continue
			if not CLIP.grow(82).has_point(point): continue
			stream.append(point)
			stream.append(direction)
			stream.append(Vector2(direction.angle()+PI/2,height))
			stream.append(size)
			stream.append(Vector2(0.875,tracer))
			stream.append(pos if i%5 != 1 and not space and height > 0 else Vector2.INF)
			stream.append(muzzle)
		query.order_flights(order)
		query.take_flight(dropped)
		query.append_flights(1)
		reused = query.seed_flight(Vector2(190,95),Vector2.RIGHT,600,1,600,null,0,0,1,false,true,false,-1,1,0,Vector2.INF,0.0,false)

	func _draw() -> void:
		trails.begin_draw()
		if direct:
			stop = query.paint_flights(self,trails,SHEET,CLIP,SUN,0,66,true)
		else:
			trails.draw_rounds(self,SHEET,stream,SUN)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("Trail render parity SKIP (needs renderer)")
		quit()
		return
	var viewport := SubViewport.new()
	viewport.disable_3d = true
	viewport.size = Vector2i(336, 184)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.transparent_bg = true
	root.add_child(viewport)
	var canvas := TrailCanvas.new()
	var script := ReferenceTrails.new()
	var native := preload("res://scripts/core/battle_backend.gd").required("WarTrailBuffer")
	canvas.buffer = script
	viewport.add_child(canvas)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1818
	var checks := 0
	for turn in 8:
		var points := PackedVector2Array()
		var styles := PackedInt32Array()
		for i in 400:
			var start := Vector2(rng.randf_range(-40,380),rng.randf_range(-30,230))
			var end := start + Vector2.from_angle(rng.randf_range(0,TAU))*rng.randf_range(1,90)
			var data := {"alpha": 0.35, "width": 5+i%9, "lifetime": (i%7+1)*0.07}
			if i%3 != 0:
				data.texture = "res://assets/effects/trails/" + ("RocketTrailLine_1.png" if i%2 else "Beam_TrailLine_1_Pink.png")
			script.emit(start,end,data)
			points.append(start)
			points.append(end)
			styles.append(native.style_index(data))
		native.emit_batch(points,styles)
		for buffer in [script,native]:
			buffer.step(0.08)
			if turn == 7: buffer.clear()
		canvas.buffer = script
		canvas.queue_redraw()
		await RenderingServer.frame_post_draw
		var expected := viewport.get_texture().get_image()
		canvas.buffer = native
		canvas.queue_redraw()
		await RenderingServer.frame_post_draw
		var actual := viewport.get_texture().get_image()
		if script.size() != native.size() or expected.get_used_rect().has_area() != (turn != 7) or expected.get_data() != actual.get_data():
			print("Image differences ", actual.compute_image_metrics(expected,false))
			push_error("Trail render mismatch on iteration %s with %s vs %s segments" % [turn, script.size(), native.size()])
			quit(1)
			return
		checks += 1
	# The alternating short runs above exercise order, clipping and fades.
	# A homogeneous stream must also exercise the instanced draw itself.
	var tracer := {"alpha":0.75, "width":6, "lifetime":0.5,
		"texture":"res://assets/effects/trails/RocketTrailLine_1.png"}
	# Exercise the triangle buffer, distinct from short individual draws and
	# from a single MultiMesh. Include overlapping, slanted, faded quads.
	for band in 2:
		var style := tracer.duplicate()
		if band == 1: style.texture = "res://assets/effects/trails/Beam_TrailLine_1_Pink.png"
		for i in 16:
			var origin := Vector2(35 + 32*(i%8), 40 + 64*(i>>3) + band*14)
			for buffer in [script, native]:
				buffer.emit(origin,origin+Vector2(27,20-30*band),style)
	canvas.buffer = script
	canvas.queue_redraw()
	await RenderingServer.frame_post_draw
	var mixed := viewport.get_texture().get_image()
	native.begin_draw()
	canvas.buffer = native
	canvas.queue_redraw()
	await RenderingServer.frame_post_draw
	var batched := viewport.get_texture().get_image()
	if native.visible_trails != 32 or native.trail_draws != 2 or not mixed.get_used_rect().has_area() or mixed.get_data() != batched.get_data():
		push_error("Mixed trail mismatch %s" % mixed.compute_image_metrics(batched,false))
		quit(1)
		return
	script.clear()
	native.clear()
	for i in 64:
		var start := Vector2(28 + (i % 8) * 35, 19 + (i >> 3) * 19)
		var end := start + Vector2(28, 0)
		for buffer in [script, native]:
			buffer.emit(start, end, tracer)
	canvas.buffer = script
	canvas.queue_redraw()
	await RenderingServer.frame_post_draw
	var reference := viewport.get_texture().get_image()
	native.begin_draw()
	canvas.buffer = native
	canvas.queue_redraw()
	await RenderingServer.frame_post_draw
	var rendered := viewport.get_texture().get_image()
	var metrics := rendered.compute_image_metrics(reference, false)
	if native.visible_trails != 64 or native.trail_draws != 1 or not reference.get_used_rect().has_area() \
			or metrics.max > 1.0:
		push_error("Instanced trail mismatch %s %s %s" % [native.visible_trails, native.trail_draws, metrics])
		quit(1)
		return
	canvas.visible = false
	var rounds := RoundCanvas.new()
	rounds.prepare()
	viewport.add_child(rounds)
	await RenderingServer.frame_post_draw
	var expected_rounds := viewport.get_texture().get_image()
	rounds.direct = true
	rounds.queue_redraw()
	await RenderingServer.frame_post_draw
	var direct_rounds := viewport.get_texture().get_image()
	if rounds.stop != 65 or rounds.dropped != rounds.reused or rounds.query.painted_flights != 64 or rounds.query.flight_publications != 0 \
			or rounds.trails.round_draws != 1 or not expected_rounds.get_used_rect().has_area() or expected_rounds.get_data() != direct_rounds.get_data():
		push_error("Resident round mismatch %s %s %s" % [rounds.stop,rounds.query.painted_flights,direct_rounds.compute_image_metrics(expected_rounds,false)])
		quit(1)
		return
	print("Trail render parity PASS frames=", checks, " instanced=", native.visible_trails, " resident=", rounds.query.painted_flights, " metrics=", metrics)
	quit()
