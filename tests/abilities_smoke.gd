extends SceneTree
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var session = root.get_node("Session"); var catalog = root.get_node("Catalog")
	session.reset_formation(); session.create_room(); session.room.team_size = 1; session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new(); root.add_child(world); world.set_physics_process(false)
	var actor = world.player
	var systems := 0; var forms := 0; var flights := 0; var failed := 0
	for entry in catalog.entries:
		actor.configure(session.default_config(entry.id))
		actor.order_system = false; actor.order_flight = false; actor.order_transform = false
		var system: Dictionary = actor.abilities.find_type(["overdrive", "overboost", "fullboost"])
		if not system.is_empty():
			actor.order_system = true
			for frame in range(70): actor.abilities.step(1.0 / 60)
			if actor.abilities.active.is_empty(): failed += 1; print("FAIL system ", entry.id)
			else: systems += 1
			actor.visual.update_pose(0.1)
			actor.order_system = false
		var transform: Dictionary = actor.abilities.find_type(["transform"])
		if not transform.is_empty():
			actor.order_transform = true; actor.abilities.step(0.1)
			if not actor.config.get("transformed", false): failed += 1; print("FAIL transform ", entry.id)
			else: forms += 1
			actor.visual.update_pose(0.1)
		var flight: Dictionary = actor.abilities.find_type(["flight"])
		if not flight.is_empty():
			actor.order_flight = true; actor.abilities.step(0.1)
			if actor.abilities.flying: flights += 1
			else: failed += 1; print("FAIL flight ", entry.id)
		await process_frame
	print("ABILITIES systems=", systems, " transforms=", forms, " flight=", flights, " failures=", failed)
	world.queue_free(); await process_frame; await process_frame; quit(failed)