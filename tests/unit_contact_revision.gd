extends SceneTree

func _initialize(): call_deferred("run")

func run():
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	var stationary = world.player
	var other = world.actors[1]
	for unit in [stationary, other]:
		unit.set_deployment_pending(false)
		unit.entry_remaining = 0
	await physics_frame
	var failures := 0
	for axis in [Vector2.DOWN, Vector2.UP, Vector2.RIGHT, Vector2.LEFT]:
		# Isolate layer 2 from terrain. Approach first, then release input
		# while the other unit moves along the contact tangent.
		other.position = Vector2(-2400,-2400)
		stationary.position = other.position - axis * 60.1
		for unit in [stationary, other]:
			unit.collision_mask = 2
			unit.velocity = Vector2.ZERO
		await physics_frame
		for frame in 8:
			await physics_frame
			other.move_and_slide()
			stationary.velocity = axis * 90
			stationary.move_and_slide()
		var start: Vector2 = stationary.position
		var gap := start.distance_to(other.position)
		for frame in 24:
			await physics_frame
			other.velocity = axis.orthogonal() * 180
			other.move_and_slide()
			stationary.velocity = Vector2.ZERO
			stationary.move_and_slide()
		var drift := start.distance_to(stationary.position)
		var pass_test := absf(gap - 60) < 0.5 and drift < 0.5
		if not pass_test: failures += 1
		print("PASS" if pass_test else "FAIL", " axis=",axis," gap=",gap," drift=",drift)
	print("UNIT CONTACT failures=",failures)
	quit(failures)
