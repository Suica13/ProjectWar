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
	batch.submit(w.spatial.native_grid, w.sensor_batch)
	check(batch.uploads == 0, "unchanged pose does not re-upload atlas rows")
	actor.visual.modulate = Color(0.8, 0.5, 0.4, 1)
	batch.submit(w.spatial.native_grid, w.sensor_batch)
	check(batch.uploads > 0, "modulation invalidates the existing parts")
	actor.visual.modulate = tint
	batch.submit(w.spatial.native_grid, w.sensor_batch)
	check(batch.uploads > 0 and batch.instances == instances, "restore modulation without rebinding")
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
	w.queue_free()
	for i in 3: await process_frame
	print("BATCH RENDER ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)
