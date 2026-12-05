extends SceneTree
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var session = root.get_node("Session")
	var catalog = root.get_node("Catalog")
	session.reset_formation(); session.create_room(); session.room.team_size = 1; session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new(); root.add_child(world)
	world.set_physics_process(false); world.ai_enabled = false
	var actor = world.player
	var enemy = world.actors[1]
	var checked := 0
	for entry in catalog.entries:
		var kits: Array = entry.kits.duplicate()
		for kit in entry.get("ai_kits", []):
			if not kits.any(func(item): return item.id == kit.id): kits.append(kit)
		for kit in kits:
			actor.configure(session.default_config(entry.id, kit.id))
			actor.position = Vector2(4000, 3000); actor.facing = 0
			for slot in range(actor.weapon_ids.size()):
				var weapon: Dictionary = actor.weapon_data(slot)
				if weapon.get("disabled", false) or weapon.get("placeholder", false): continue
				actor.restore(); enemy.restore(); enemy.invulnerable = 0; enemy.position = actor.position + Vector2(180, 0)
				world.spatial.rebuild(world.actors); actor.slot = slot
				if not actor.arsenal.trigger(slot): continue
				for frame in range(120):
					actor.arsenal.step(1.0 / 60); world.projectile_system.step(1.0 / 60)
				world.projectiles.clear(); world.effects.clear(); checked += 1
		await process_frame
	print("WEAPON SMOKE: ", checked, " weapon configurations emitted")
	world.queue_free(); await process_frame; await process_frame; quit()