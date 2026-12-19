extends SceneTree
## Run with a real renderer. Compare repeated reuse, in-order transparency,
## switching between textured and line segments, culling and reset.

class TrailCanvas extends Node2D:
	var buffer: RefCounted
	var clip := Rect2(20, 10, 300, 160)
	var textures := {}
	func texture(file: String) -> Texture2D:
		if not textures.has(file): textures[file] = load(file)
		return textures[file]
	func _draw() -> void:
		buffer.paint(self, clip)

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
	var script = load("res://scripts/components/projectile_system.gd").TrailBuffer.new()
	var native := preload("res://scripts/core/battle_backend.gd").create("WarTrailBuffer", "--script-trails")
	if native == null:
		push_error("Managed trail buffer unavailable")
		quit(1)
		return
	canvas.buffer = script
	viewport.add_child(canvas)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1818
	var checks := 0
	for turn in 8:
		for i in 400:
			var start := Vector2(rng.randf_range(-40,380),rng.randf_range(-30,230))
			var end := start + Vector2.from_angle(rng.randf_range(0,TAU))*rng.randf_range(1,90)
			var data := {"alpha": 0.35, "width": 5+i%9, "lifetime": (i%7+1)*0.07}
			if i%3 != 0:
				data.texture = "res://assets/effects/trails/" + ("RocketTrailLine_1.png" if i%2 else "Beam_TrailLine_1_Pink.png")
			script.emit(start,end,data)
			native.emit(start,end,data)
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
	print("Trail render parity PASS frames=", checks)
	quit()
