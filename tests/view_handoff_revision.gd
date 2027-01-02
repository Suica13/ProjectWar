extends SceneTree
## Manually advance a real training world while withholding its display frame.
## Duplicating the display must not advance either time or trail emission.
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(passed: bool, message: String) -> void:
	if not passed:
		failures += 1
		push_error(message)

func _run() -> void:
	var session = root.get_node("Session")
	session.save_path = "user://view_handoff_test.json"
	session.reset_formation()
	session.formation[0] = session.default_config("RGM_79", "machine_gun")
	session.create_room()
	session.room.merge({"team_size":1, "enemies":1, "player_team":0, "training":true,
		"duration":3600, "fog_of_war":false}, true)
	session.select_map("TRAINING")
	var arena = load("res://tests/thousand/arena_world.gd")
	var w = arena.new()
	w.population = 64
	w.stage = arena.Stage.MOTION
	root.add_child(w)
	while w.prepare_deployment(20000) < 1.0: await process_frame
	# Keep both callbacks enabled during this synchronous burst. Disabling
	# either one selects the manual preview path that consumes every step.
	# There is no await before the explicit manual-mode check below.
	w.running = true
	var sim = w.simulation
	var start: float = sim.elapsed
	var trail: float = w.blade_trails.clock
	var dt := 1.0/60.0
	var snapshots: int = w.unit_batch.snapshots
	for step in 3: w._physics_process(dt)
	check(sim.published_steps == 3 and sim.presented_steps == 0, "unpainted steps")
	check(is_equal_approx(sim.elapsed, start+dt*3), "fixed simulation time")
	check(w.unit_batch.snapshots == snapshots and w.blade_trails.clock == trail, "no draw during simulation")
	w._process(0.05)
	check(sim.presented_steps == 3 and sim.coalesced_steps == 2, "three steps share one presentation")
	check(is_equal_approx(w.blade_trails.clock, trail+dt*3), "trails consumed the full interval")
	var position: Vector2 = w.actors[1].position
	var age: float = w.actors[1].visual.clock
	w._process(0.007)
	check(w.actors[1].position == position and w.actors[1].visual.clock == age, "display did not update gameplay")
	check(sim.take_view_time() == 0.0 and is_equal_approx(w.blade_trails.clock, trail+dt*3), "no replay")
	w.set_process(false)
	w._physics_process(dt)
	check(sim.presented_steps == 4 and sim.coalesced_steps == 2, "manual stepping consumes its own interval")
	w.queue_free()
	await process_frame
	print("VIEW HANDOFF failures=", failures)
	quit(int(failures != 0))
