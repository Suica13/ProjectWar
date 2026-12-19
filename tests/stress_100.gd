extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	var map_id := "NEWCITY_01"
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--"):
			map_id = arg
			break
	session.select_map(map_id)
	if session.city.id != map_id:
		push_error("Unexpected stress map")
		quit(1)
		return
	# Normal room capacity is map-dependent. The stress test needs 50 vs 50.
	session.room.team_size = 50
	session.room.enemies = 50
	seed(1818)
	session.room.target = 9999
	session.room.duration = 600
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.projectile_system.rng.seed = 1818
	world.ai_formations[world.player.actor_id] = {"slots": world.ai.make_formation(0, 0), "ready": [0.0, 0.0, 0.0, 0.0], "active": 0}
	world.player.is_player = false
	var starts: Array = []
	var unique := {}
	for actor in world.actors:
		# Without the deployment screen all units are parked off-map.
		actor.position = actor.initial_position
		actor.set_deployment_pending(false)
		starts.append(actor.position)
		unique[actor.position] = true
	var samples: Array = []
	var peak_projectiles := 0
	var started := Time.get_ticks_msec()
	for frame in range(3600):
		await physics_frame
		samples.append(world.physics_usec)
		peak_projectiles = maxi(peak_projectiles, world.projectiles.size())
		if frame % 600 == 599:
			print("SIM ", frame + 1, " kills=", world.kills, " projectiles=", world.projectiles.size())
	var moved := 0
	for index in range(world.actors.size()):
		if world.actors[index].position.distance_to(starts[index]) > 100:
			moved += 1
	samples.sort()
	var total := 0.0
	for value in samples:
		total += value
	var report := {"map": map_id, "actors": world.actors.size(), "simulated_seconds": world.elapsed,
		"unique_spawn_positions": unique.size(), "moved_over_100": moved,
		"kills": world.kills, "peak_projectiles": peak_projectiles,
		"mean_simulation_ms": total / samples.size() / 1000.0,
		"p95_simulation_ms": samples[int(samples.size() * 0.95)] / 1000.0,
		"peak_simulation_ms": world.peak_physics_usec / 1000.0,
		"profile_totals_usec": world.profile_totals, "ai_updates": world.ai_updates, "paths_computed": world.paths_computed,
		"wall_seconds": (Time.get_ticks_msec() - started) / 1000.0,
		"renderer": DisplayServer.get_name(), "note": "CPU simulation measurement; not Android or GPU frame rate"}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/verification"))
	var file := FileAccess.open("res://artifacts/verification/stress-100-" + map_id + ".json", FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "\t"))
	file.close()
	print(JSON.stringify(report))
	var passed: bool = world.actors.size() == 100 and unique.size() == 100 and moved >= 70 and world.kills > 0 and peak_projectiles <= world.MAX_PROJECTILES
	world.queue_free()
	await process_frame
	await process_frame
	print("STRESS ", "PASS" if passed else "FAIL")
	quit(0 if passed else 1)
