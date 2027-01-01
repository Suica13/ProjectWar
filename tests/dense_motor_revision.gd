extends SceneTree
## --headless --fixed-fps 60 --script res://tests/dense_motor_revision.gd -- --verify-motion
## The near half covers three cases: a genuine recovery margin,
## a gap inside the broad phase, and an airborne/ground overlap.
## The large hull should not force engine sweeps on faraway pairs.
func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("TRAINING")
	session.room.team_size = 40
	session.room.enemies = 40
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled = false
	var space = preload("res://scripts/core/battle_backend.gd").required("WarMotionSpace")
	if space == null or world.actors.size() != 80:
		push_error("Dense motor check requires managed motion and 80 actors.")
		quit(1)
		return
	var terrain := PackedByteArray()
	terrain.resize(128 * 128)
	space.configure(terrain, 128, 64.0)
	for i in world.actors.size():
		var unit = world.actors[i]
		unit.configure(session.default_config("RGM_79"))
		unit.set_deployment_pending(false)
		unit.entry_remaining = 0.0
		var pair: int = i >> 1
		var gap := 60.5 if i < 40 else 106.0
		if i < 20:
			unit.safe_margin = 0.8
			gap = 60.79
		if i >= 30 and i < 40: gap = 59.5
		unit.position = Vector2(640 + (pair % 5) * 400 + (i % 2) * gap, 640 + floori(pair / 5.0) * 320)
		unit.velocity = Vector2.ZERO
		unit.order_move = Vector2.ZERO if i < 40 else Vector2.DOWN
		unit.order_aim = Vector2.DOWN
		var circle := CircleShape2D.new()
		circle.radius = 96.0 if i == 79 else 30.0
		if i == 79: unit.position += Vector2.RIGHT * 100.0
		unit.get_node("BodyCollision").shape = circle
		space.register_body(unit, circle, unit.motor.native_kernel)
	await physics_frame
	for i in world.actors.size():
		var unit = world.actors[i]
		var layer := 4 if i >= 30 and i < 40 and i % 2 == 1 else 2
		unit.collision_layer = layer
		unit.collision_mask = layer
	var late_input := false
	var moving := PackedInt32Array(range(world.actors.size()))
	for frame in 16:
		# A remote seat can be corrected between steps. Changing just this
		# hull must not disable safe sweeps on unrelated lines of troops.
		world.actors[79].position.x += 64.0 if frame % 2 == 0 else -64.0
		await physics_frame
		world.spatial.rebuild(world.actors)
		space.begin_roster(world.spatial.native_grid)
		# The batch cannot assume that commands stop changing after the
		# grid snapshot. Force one hull outside its movement envelope.
		if frame == 8: world.actors[52].knockback = Vector2(0, 1200)
		if frame == 9: world.actors[52].knockback = Vector2.ZERO
		if frame == 6:
			world.actors[77].facing = 0.0
			world.actors[77].order_aim = Vector2.UP
			world.actors[77].order_move = Vector2.LEFT
		space.move_roster(world.spatial.native_grid, moving, world.get_physics_process_delta_time())
		if frame == 6:
			late_input = world.actors[77].facing < 0 and world.actors[77].velocity.x < 0
		space.end_step()
	var counts: PackedInt64Array = space.counts()
	var ok := counts[0] > 0 and counts[2] == 0
	ok = ok and counts[0] >= 80 * 12 and counts[1] >= 36 * 12 and counts[1] < counts[0]
	var batch: PackedInt64Array = space.batch_counts()
	var predictions: PackedInt64Array = space.sweep_counts()
	var rows: PackedInt64Array = space.row_counts()
	ok = ok and late_input and rows[0] == 80 * 16
	print("MOTION ROWS solved=", rows[0], " parallel=", rows[1], " late_input=", late_input)
	# Every hull is sampled or confirmed against the previous commit. In
	# --verify-motion cached poses are always re-read for an exact comparison.
	ok = ok and batch[0] + batch[1] + predictions[0] == 80 * 16 and batch[2] >= 36 * 12
	ok = ok and predictions[0] + predictions[1] >= 76 * 12
	ok = ok and predictions[2] >= 30 * 12 and predictions[3] > 0
	var narrow: PackedInt64Array = space.contact_counts()
	ok = ok and batch[3] >= 28 * 12 and batch[3] < counts[0]
	ok = ok and narrow[0] >= 10 * 12 and narrow[1] >= 10 * 12
	ok = ok and counts[0] - counts[1] >= 20 * 12 and counts[1] >= 56 * 12
	print("CONTACT BATCH gaps=", narrow[0], " layers=", narrow[1])
	var rider = world.actors[0]
	var wall := StaticBody2D.new()
	world.add_child(wall)
	var area := Rect2(rider.position - Vector2(30, 30), Vector2(60, 60))
	for i in 2:
		rider.state_kernel.allow_roof_exit(wall, area)
	var rays := func():
		return world.projectile_system.terrain_query(rider, rider.team, rider.position, rider.position + Vector2.RIGHT * 200).exclude
	var inside: bool = rider.state_kernel.leaving_roof and wall in rider.get_collision_exceptions() and rays.call().count(wall.get_rid()) == 1
	rider.position = Vector2(area.end.x + 39, area.get_center().y)
	rider.motor.step(1.0 / 60.0)
	var margin: bool = rider.state_kernel.leaving_roof
	rider.position = Vector2(area.end.x + 41, area.get_center().y)
	rider.motor.step(1.0 / 60.0)
	var outside: bool = not rider.state_kernel.leaving_roof and wall not in rider.get_collision_exceptions() and wall.get_rid() not in rays.call()
	ok = ok and inside and margin and outside
	print("ROOF EXIT inside=", inside, " margin=", margin, " outside=", outside)
	print("SWEEP BATCH reused=", predictions[0], " confirmed=", predictions[1], " accepted=", predictions[2], " outliers=", predictions[3])
	print("MOTION BATCH direct_state=",batch[0]," server_state=",batch[1]," commits=",batch[2]," mask_reads=",batch[3])
	print("DENSE MOTOR sweeps=", counts[0], " direct=", counts[1], " mismatches=", counts[2], " ok=", ok)
	world.queue_free()
	await process_frame
	quit(0 if ok else 1)
