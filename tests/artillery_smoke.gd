extends SceneTree
var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, title: String):
	print("PASS: " if ok else "FAIL: ", title)
	if not ok: failures += 1
func run():
	var session = root.get_node("Session")
	session.reset_formation(); session.create_room(); session.room.team_size = 1; session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new(); root.add_child(world)
	world.set_physics_process(false); world.ai_enabled = false
	var actor = world.player
	var slot := -1
	for id in ["RX_75", "RX_75R", "MS_06K", "RTX_440"]:
		actor.configure(session.default_config(id))
		for index in actor.model.main_slots + actor.model.secondary_slots:
			if actor.weapon_data(index).has("mortar"): slot = index; break
		if slot >= 0: break
	check(slot >= 0, "source mortar loadout available")
	if slot >= 0:
		actor.position = Vector2(4000, 3000); actor.invulnerable = 0
		var target := Vector2(4200, 3000)
		check(not actor.arsenal.request_artillery(slot, Vector2(-1, -1)), "reject off-map artillery target")
		check(actor.arsenal.request_artillery(slot, target), "accept legal artillery target")
		check(actor.arsenal.channel_remaining > 0, "artillery enters channel")
		check(not actor.arsenal.request_artillery(slot, target), "channel prevents duplicate salvo")
		actor.order_target = Vector2(6000, 5000)
		for frame in range(240): actor.arsenal.step(1.0 / 60)
		check(world.projectile_system.active.size() > 0, "scheduled salvo emits shells")
		if world.projectile_system.active.size() > 0:
			var shell = world.projectile_system.active[0]
			check(shell.weapon.runtime_ground_target == target, "salvo retains confirmed map target")
			check(shell.ground and shell.life > 0 and shell.position == shell.destination, "shell uses delayed ground impact")
			check(shell.direction == Vector2.DOWN and shell.speed == 0, "actual mortar shell has vertical orientation and no horizontal velocity")
			var old_visual: Vector2 = world.projectile_system.visual_position(shell)
			world.projectile_system.step(0.05)
			var new_visual: Vector2 = world.projectile_system.visual_position(shell)
			check(is_equal_approx(old_visual.x,new_visual.x) and new_visual.y > old_visual.y, "actual mortar descends vertically each simulation step")
	for kit in ["machine_gun", "big_gun"]:
		actor.configure(session.default_config("MS_06K", kit))
		var main: Array = actor.model.main_slots
		var secondary: Array = actor.model.secondary_slots
		check(actor.model.kit == kit and main.size() == 3 and actor.weapon_data(main[2]).id == "Common_Mortar", kit + " mortar occupies main slot 3")
		check(secondary.size() == 1 and actor.weapon_data(secondary[0]).id == "Common_Cannon", kit + " direct cannon remains available")
		if main.size() < 3: continue
		actor.position = Vector2(4000, 3000)
		actor.switch_weapon(main[2])
		for frame in range(90): actor.arsenal.step(1.0 / 60)
		check(actor.slot == main[2] and actor.weapon_data(actor.slot).muzzle.layer == "MS_06K_Cannon", kit + " switches to shoulder mortar")
		var before: int = world.projectile_system.active.size()
		check(actor.arsenal.request_artillery(actor.slot, Vector2(4200, 3000)), kit + " accepts mortar target")
		for frame in range(240): actor.arsenal.step(1.0 / 60)
		check(world.projectile_system.active.size() > before, kit + " fires mortar salvo")
	world.queue_free(); await process_frame; await process_frame
	print("ARTILLERY failures=", failures); quit(failures)