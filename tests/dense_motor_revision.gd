extends SceneTree
## --headless --fixed-fps 60 --script res://tests/dense_motor_revision.gd -- --verify-motion
## Half of the units are near contact. A single large hull should not
## force engine sweeps on the spaced-out half of the line.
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
	var space = preload("res://scripts/core/battle_backend.gd").create("WarMotionSpace", "--engine-motion")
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
	for unit in world.actors:
		unit.collision_layer = 2
		unit.collision_mask = 2
	for frame in 16:
		await physics_frame
		space.begin_step()
		for unit in world.actors:
			unit.motor.step(1.0 / 60.0)
		space.end_step()
	var counts: PackedInt64Array = space.counts()
	var ok := counts[0] > 0 and counts[2] == 0
	if "--classic-crowd" not in OS.get_cmdline_user_args():
		ok = ok and counts[0] >= 80 * 12 and counts[1] >= 36 * 12 and counts[1] < counts[0]
	print("DENSE MOTOR sweeps=", counts[0], " direct=", counts[1], " mismatches=", counts[2], " ok=", ok)
	world.queue_free()
	await process_frame
	quit(0 if ok else 1)
