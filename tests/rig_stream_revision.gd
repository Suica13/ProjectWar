extends SceneTree
## Compare two submissions at the same clock. The first uses the live roster
## stream. The second forces a fresh authoring sample at that exact instant.
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 5: push_error(message)

func _run() -> void:
	if DisplayServer.get_name() == "headless":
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
	w.population = 128
	w.stage = arena.Stage.POSE
	root.add_child(w)
	w.set_process(false)
	w.camera.zoom = Vector2.ONE * 0.38
	w.camera.force_update_scroll()
	while w.prepare_deployment(20000) < 1.0: await process_frame
	w.process_mode = Node.PROCESS_MODE_DISABLED
	w.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var batch = w.unit_batch
	# Render just the body atlas. The main viewport has unrelated animated
	# map shaders, pulses and nicknames whose clocks advance between draws.
	var canvas := SubViewport.new()
	canvas.size = Vector2i(1024,640)
	canvas.transparent_bg = true
	# This texture is read back, never attached to an on-screen control.
	# Draw both samples explicitly even if the backend culls unused targets.
	canvas.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	canvas.world_2d = w.get_world_2d()
	canvas.canvas_cull_mask = 1 << 17
	root.add_child(canvas)
	canvas.canvas_transform = Transform2D(0.0,Vector2.ONE*0.52,0.0,Vector2(canvas.size)*0.5-w.midpoint*0.52)
	var compared := 0
	var reactions := 0
	var swings := 0
	const STEPS := 18
	for step in STEPS:
		# The second half changes from walking to thrust, then to rifle fire.
		var tick := 12000 + step * 48
		for actor in w.actors:
			var v = actor.visual
			v.moving = true
			v.boosting = step >= 4
			if step == 6 and actor.actor_id % 3 == 0: v.play_attack("Common_Shoot_A")
			if step == 8:
				actor.stun_remaining = 0.45
				v.attack_clip = ""
				v.state_clip = "Common_Stagger"
				v.clock = 0.0
			if step == 13:
				actor.stun_remaining = 0.0
				v.state_clip = ""
				for slot in actor.arsenal.simulated_slots:
					var weapon: Dictionary = actor.weapon_data(slot)
					if weapon.get("combos", []).is_empty(): continue
					actor.slot = slot
					v.weapon_slot = slot
					actor.arsenal.combo_slot = slot
					actor.arsenal.combo = 0
					v.play_attack(weapon.combos[0].get("clip",weapon.get("clip","Common_Melee_A")))
					break
			if step >= 13: actor.arsenal.combo_age = (step-13)*0.11
			v.timeline.advance(actor.state_kernel, 1.0/60, tick)
			if step >= 8:
				match v.timeline.action_pose(actor.state_kernel):
					8: swings += 1
					16: reactions += 1
		var before: int = batch.streamed_frames
		w._project_view(tick,tick)
		compared += batch.streamed_frames - before
		for plane in batch.get_children(): plane.visibility_layer |= 1 << 17
		batch.visibility_layer |= 1 << 17
		w.visibility_layer |= 1 << 17
		await RenderingServer.frame_post_draw
		var first := canvas.get_texture().get_image()
		check(first.get_used_rect().get_area() > 80000,"empty atlas")
		for actor in w.actors:
			var v = actor.visual
			var pose = v.submitted_frame
			var weapon: int = actor.slot
			var hp: float = actor.hp
			# Force a fresh full authoring evaluation and compare the resulting bones.
			v.update_pose(0.0,true,true)
			check(pose != null and v.submitted_frame.values == pose.values,"pose mismatch %d/%d"%[step,actor.actor_id])
			check(actor.slot == weapon and actor.hp == hp,"draw modified simulation")
		batch.submit(w.spatial.native_grid,w.sensor_batch)
		await RenderingServer.frame_post_draw
		var second := canvas.get_texture().get_image()
		check(first.get_data() == second.get_data(),"pixel mismatch on frame %d" % step)
	check(compared > w.population,"no shared locomotion was submitted")
	check(reactions > w.population and swings > w.population, "exercise both non-looping tracks")
	# Two displays per simulation step, with occasional missed interpolation
	# frames. A missed sample is due again on the next physics step.
	w.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	w.presented_count = w.population
	for actor in w.actors:
		actor.arsenal.combo = -1
		actor.arsenal.combo_slot = -1
		actor.visual.attack_clip = ""
		actor.visual.boosting = false
		actor.visual.moving = true
	var before_spare: int = w.simulation.spare_poses
	for step in 32:
		var tick := 30000 + step
		for actor in w.actors: actor.visual.timeline.advance(actor.state_kernel,1.0/60,tick)
		w._project_view(tick,tick)
		if step % 4 == 0: continue
		var clock: float = w.actors[3].visual.clock
		var prior := []
		for actor in w.actors: prior.append(actor.visual.submitted_frame)
		w._project_view(tick,tick)
		var after: int = w.simulation.poses_drawn
		w._project_view(tick,tick)
		check(after == w.simulation.poses_drawn and clock == w.actors[3].visual.clock,"no double advance")
		for actor in w.actors:
			var v = actor.visual
			if v.last_submit_tick != tick or prior[actor.actor_id] == v.submitted_frame: continue
			var pose = v.submitted_frame
			v.update_pose(0.0,true,true)
			check(pose.values == v.submitted_frame.values,"late pose differs from live skeleton")
	check(w.simulation.spare_poses > before_spare,"interpolated displays used spare pose budget")
	# Cross both overview thresholds while an ordinary sword stays equipped.
	# Locking switches just this AI back to a fully extended dynamic blade.
	var bot = w.actors[2]
	var visual = bot.visual
	var blade: int = bot.model.main_slots[0]
	bot.slot = blade
	visual.weapon_slot = blade
	visual.update_pose(0.0)
	check(not visual.energy_sabers.is_empty(), "normal distance uses mesh")
	if not visual.energy_sabers.is_empty():
		var sprite: Sprite2D = visual.energy_sabers.values()[0].sprite
		var slot: int = bot.slot
		var serial := 40000
		for zoom in [0.24, 0.32, 0.32, 0.24, 0.40]:
			serial += 1
			bot.viewer_locked = serial == 40003
			w.camera.zoom = Vector2.ONE * zoom
			visual.timeline.advance(bot.state_kernel,1.0/60,serial)
			w._project_view(serial,serial)
			var sheet := serial in [40001, 40002, 40004]
			check(visual.energy_sabers.is_empty() == sheet, "blade detail at step %d" % serial)
			check(sprite.visible and sprite.frame == 1 and (sprite.material == null) == sheet, "one deployed blade")
			check(not w.player.visual.timeline.compact_blades and bot.slot == slot, "player and weapon unchanged")
			if not sheet and not visual.energy_sabers.is_empty():
				check(visual.energy_sabers.values()[0].shape.x == 1.0, "do not replay extension")
			await RenderingServer.frame_post_draw
	print("RIG STREAM checks=",checks," shared=",compared," images=",STEPS," swings=",swings," reactions=",reactions," failures=",failures)
	canvas.queue_free()
	w.queue_free()
	await process_frame
	quit(1 if failures else 0)
