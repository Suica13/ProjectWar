extends SceneTree
func _initialize(): call_deferred("run")
func run():
	var session = root.get_node("Session")
	var catalog = root.get_node("Catalog")
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.ai_enabled = false
	world.set_physics_process(false)
	var count := 0
	var failures := 0
	for entry in catalog.entries:
		var kits: Array = entry.kits.duplicate()
		for kit in entry.get("ai_kits", []):
			if not kits.any(func(item): return item.id == kit.id): kits.append(kit)
		for kit in kits:
			world.player.configure(session.default_config(entry.id, kit.id))
			world.player.visual.update_pose(0.1)
			world.player.tick(1.0/60)
			assert(world.player.model.unit.id == entry.id)
			assert(world.player.hp > 0)
			if int(world.player.model.cost) != int(kit.cost):
				print("COST MISMATCH ", entry.id, " ", kit.id, " expected ", kit.cost, " actual ", world.player.model.cost)
				failures += 1
			count += 1
		await process_frame
	print("CATALOG PASS: ", catalog.entries.size(), " units / ", count, " loadouts")
	world.queue_free()
	await process_frame
	quit(failures)