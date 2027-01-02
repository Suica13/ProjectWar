extends SceneTree
## Use a real atlas, real rig rebuilds and an actual renderer. Leave combat
## paused so only changes made below can alter the submitted instance count.
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, title: String) -> void:
	checks += 1
	if ok: return
	failures += 1
	push_error(title)

func run() -> void:
	if DisplayServer.get_name() == "headless":
		print("Atlas test needs a graphical renderer")
		quit(2)
		return
	var session = root.get_node("Session")
	session.reset_formation()
	session.formation[0] = session.default_config("RGM_79", "machine_gun")
	session.create_room()
	session.room.merge({"team_size":1, "enemies":1, "player_team":0, "training":true,
		"duration":3600, "fog_of_war":false}, true)
	session.select_map("TRAINING")
	var arena = load("res://tests/thousand/arena_world.gd")
	var w = arena.new()
	w.population = 64
	w.stage = arena.Stage.POSE
	root.add_child(w)
	while w.prepare_deployment(20000) < 1.0: await process_frame
	for i in 3: await RenderingServer.frame_post_draw
	var batch = w.unit_batch
	var actor = w.actors[2]
	var instances: int = batch.instances
	var count: int = batch.units
	var lights: int = w.sensor_batch.batched
	check(count == w.population - 1 and instances > count and batch.draws < count, "visible AI uses shared atlas draws")
	check(lights > 0 and w.sensor_batch.draws < lights, "LED masks use shared pages")
	# Submit twice in the same frame so the interpolation fraction is
	# identical. Changing one tint must invalidate its planes just once.
	var tint: Color = actor.visual.modulate
	batch.submit(w.spatial.native_grid, w.sensor_batch)
	var steady: int = batch.stable_submissions
	var reused: int = batch.unchanged_rigs
	batch.submit(w.spatial.native_grid, w.sensor_batch)
	check(batch.uploads == 0, "unchanged pose does not re-upload atlas rows")
	check(batch.stable_submissions == steady + 1 and batch.unchanged_rigs >= reused + count,
		"an unchanged view reuses all stable instance addresses")
	actor.visual.modulate = Color(0.8, 0.5, 0.4, 1)
	batch.submit(w.spatial.native_grid, w.sensor_batch)
	check(batch.uploads > 0, "modulation invalidates the existing parts")
	actor.visual.modulate = tint
	batch.submit(w.spatial.native_grid, w.sensor_batch)
	check(batch.uploads > 0 and batch.instances == instances, "restore modulation without rebinding")
	# Same population, different rig. The previous compacted slots must not
	# survive the ownership change, even when both models use identical art.
	var other = w.actors[4]
	actor.presentation_active = false
	batch.submit(w.spatial.native_grid, w.sensor_batch)
	steady = batch.stable_submissions
	actor.presentation_active = true
	other.presentation_active = false
	batch.submit(w.spatial.native_grid, w.sensor_batch)
	check(batch.units == count - 1 and batch.uploads > 0 and batch.stable_submissions == steady,
		"same-sized roster replacement reindexes visible layers")
	other.presentation_active = true
	batch.submit(w.spatial.native_grid, w.sensor_batch)
	check(batch.instances == instances and w.sensor_batch.batched == lights,
		"same-sized replacement restores the right masks")
	# Simulate an intermediate draw on which a previously deferred pose
	# became available, without changing the authoritative root transform.
	w.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	w._project_view(11000, 11000)
	w._project_view(11000, 11000)
	var captured: int = batch.snapshots
	var rig = actor.visual.native_layers
	var original = actor.visual.battle_frame
	var sample_key := RefCounted.new()
	var shifted: PackedFloat64Array = original.values.duplicate()
	for joint in range(0, shifted.size(), 4):
		shifted[joint] += 4.0
	rig.submit(sample_key.get_instance_id(), shifted, true)
	w._project_view(11000, 11000)
	check(batch.snapshots == captured and batch.uploads > 0,
		"changed intermediate pose updates atlas without rereading the roster")
	w._project_view(11000, 11000)
	check(batch.snapshots == captured and batch.uploads == 0,
		"same intermediate pose needs no second transfer")
	rig.submit(original.get_instance_id(), original.values, true)
	w._project_view(11000, 11000)
	check(batch.uploads > 0 and batch.instances == instances, "intermediate pose restored")
	# Exercise a held far pose directly, without advancing the simulation.
	# The two seats use the same visual and immutable animation frame.
	var v = actor.visual
	var peer = w.actors[4].visual
	for model in [v, peer]:
		model.last_submit_tick = -1
		model.last_pose_window = -1
		model.submit_frame(12340, 12340, 4, true)
	batch.submit(w.spatial.native_grid, w.sensor_batch)
	var before_hits: int = batch.pose_hits
	var before_writes: int = batch.deferred_updates
	var sample = v.battle_frame
	for model in [v, peer]:
		model.native_layers.submit(sample.get_instance_id(), sample.values, true)
	check(batch.pose_hits > before_hits, "identical bindings reuse a joint matrix array")
	check(batch.deferred_updates > before_writes, "distant leaves bypass scene writes")
	v.sync_pose_nodes()
	var checked := 0
	for layer in v.active_layers:
		var data = v.compiled[layer.name]
		if data.animated or data.movement_only or data.mounted: continue
		var expected: Transform2D = data.contact_transform(sample.values)
		check(expected.is_equal_approx(data.sprite.transform), "restored joint " + str(layer.name))
		checked += 1
	check(checked > 4, "restored a full far pose for interaction")
	var peer_frame = peer.battle_frame
	peer.native_layers.submit(peer_frame.get_instance_id(),peer_frame.values,true)
	peer.submit_frame(12341,12341,1,true)
	var muzzle: Vector2 = actor.visual.muzzle_position(actor.slot)
	actor.owner_peer = 23
	await RenderingServer.frame_post_draw
	check(batch.units == count - 1, "remote player leaves the AI batch")
	check(actor.visual.muzzle_position(actor.slot) == muzzle, "changing draw ownership preserves socket")
	actor.owner_peer = 0
	actor.set_fog(true, 0.01, false)
	await RenderingServer.frame_post_draw
	check(batch.units == count - 1 and not actor.plate.visible, "fading unit is not double drawn")
	actor.set_fog(false, 0.0, true)
	await RenderingServer.frame_post_draw
	check(batch.units == count and actor.plate.visible, "contact re-entry restores model and plate")
	actor.visual.material = preload("res://shaders/unlit_canvas.tres")
	await RenderingServer.frame_post_draw
	check(batch.units == count - 1, "local material opts out")
	actor.visual.material = null
	actor.set_viewer_lock(true)
	await RenderingServer.frame_post_draw
	check(w.sensor_batch.batched < lights, "locked rig restores its local lights")
	actor.set_viewer_lock(false)
	actor.visual.build_model()
	actor.visual.update_pose(0.0)
	for i in 3: await RenderingServer.frame_post_draw
	check(batch.units == count and batch.instances == instances, "rebuilding a rig replaces its parts once")
	check(w.sensor_batch.batched == lights, "retired sensor bindings do not accumulate")
	# Check the real distant path using the same actor, at identical animation
	# time. A model rebuild invalidates its strip but must not affect peers.
	var original_zoom: Vector2 = w.camera.zoom
	var peer_actor = w.actors[4]
	var socket: Vector2 = peer.muzzle_position(peer_actor.slot)
	w.camera.zoom = Vector2.ONE * 0.38
	for i in 3: await RenderingServer.frame_post_draw
	print("BAKED cells=", batch.baked_cells, " pages=", batch.baked_pages, " drawn=", batch.baked_draws, " saved=", batch.saved_parts)
	check(batch.baked_pages > 0 and batch.baked_pages <= 4, "bounded sheets for repeated layouts")
	# Zoom also changes the number of LED parents batched. Compare exact counts
	# with the *same* grouping by forcing only the peer out with alpha.
	var far_count: int = batch.instances
	var far_saved: int = batch.saved_parts
	check(batch.baked_draws > 0 and far_saved >= 3 * batch.baked_draws and far_count < instances, "one cell replaces several planes")
	check(peer.muzzle_position(peer_actor.slot) == socket, "distant body preserves muzzle")
	var composites: int = batch.baked_draws
	peer.modulate.a = 0.5
	batch.submit(w.spatial.native_grid, w.sensor_batch)
	check(batch.baked_draws == composites - 1, "translucency preserves original per-part blending")
	check(batch.instances > far_count and batch.instances + batch.saved_parts == far_count + far_saved, "same visible layer count before and after blending")
	peer.modulate = Color.WHITE
	batch.submit(w.spatial.native_grid, w.sensor_batch)
	check(batch.baked_draws == composites, "opaque model returns to the sheet")
	w.camera.zoom = original_zoom
	for i in 3: await RenderingServer.frame_post_draw
	check(batch.instances == instances and batch.baked_draws == 0, "near zoom restores original parts")
	actor.presentation_active = false
	await RenderingServer.frame_post_draw
	check(batch.units == count - 1, "sleeping rig leaves the batch")
	actor.presentation_active = true
	await RenderingServer.frame_post_draw
	check(batch.units == count, "reactivated rig re-enters once")
	await check_body_pixels(w, actor)
	w.queue_free()
	for i in 3: await process_frame
	print("BATCH RENDER ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)

# A successful upload can still be culled by the canvas. Look at the AI
# through a small second viewport away from the world origin. Only the
# body planes can write pixels here, so LEDs, weapons and shadows cannot
# make a missing body pass the check.
func check_body_pixels(world, actor) -> void:
	const BODY_LAYER := 1 << 19
	var probe := SubViewport.new()
	probe.size = Vector2i(128, 128)
	probe.transparent_bg = true
	probe.world_2d = world.get_world_2d()
	probe.canvas_cull_mask = BODY_LAYER
	probe.render_target_update_mode = SubViewport.UPDATE_ONCE
	world.visibility_layer |= BODY_LAYER
	world.unit_batch.visibility_layer |= BODY_LAYER
	for plane in world.unit_batch.get_children():
		plane.visibility_layer |= BODY_LAYER
	root.add_child(probe)
	probe.canvas_transform = Transform2D(0, Vector2(64, 64) - actor.visual.global_position)
	await RenderingServer.frame_post_draw
	var img := probe.get_texture().get_image()
	var solid := 0
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a > 0.5: solid += 1
	check(solid > 256, "AI body visible in a viewport away from the origin (%d pixels)" % solid)
	probe.queue_free()
