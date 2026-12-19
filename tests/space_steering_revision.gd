extends SceneTree

var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	print("PASS " if ok else "FAIL ", label)
	if not ok: failures += 1

func run():
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("ORBITAL_FRONT_3BASE")
	session.room.team_size = 1
	session.room.enemies = 1
	var w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	w.ai_enabled = false
	var a = w.actors[1]
	w.player.set_deployment_pending(true)
	w.player.position = Vector2(120, 120)
	await physics_frame
	for model in ["RGM_79", "MS_09R", "SalamisClass", "FF_S3"]:
		a.configure(session.default_config(model))
		a.position = Vector2(3400, 3000)
		a.velocity = Vector2(0, 460)
		a.in_space = true
		a.set_deployment_pending(false)
		a.entry_remaining = 0
		a.facing = PI / 2
		a.is_player = false
		var goal: Vector2 = a.position + Vector2(810, 125)
		w.ai.memory.clear()
		a.path.clear()
		a.path_refresh = 0
		w.ai.issue_order(a.actor_id, "test", {"kind":"move", "position":goal})
		var spin := 0.0
		var dt := 1.0 / 60
		for tick in 900:
			w.elapsed += dt
			w.path_budget = 10
			a.path_refresh -= dt
			a.sim_time += dt
			if tick % 3 == 0:
				w.spatial.rebuild(w.actors)
				w.ai.think(a)
				if w.commands.has(a.actor_id):
					w._apply_command(a, w.commands[a.actor_id])
					w.commands.erase(a.actor_id)
			var last: float = a.facing
			a.motor.step(dt)
			if tick > 420: spin += absf(angle_difference(last, a.facing))
		var miss: float = a.position.distance_to(goal)
		check(spin < TAU * 0.2 and miss < (160 if model == "SalamisClass" else 50), "%s miss %.1f spin %.3f" % [model, miss, spin / TAU])
	# A stationary opponent is different from a stationary waypoint. Previously
	# the combat planner kept strafing even while the selected slot was melee.
	w.player.configure(session.default_config("MS_09R"))
	w.player.set_deployment_pending(false)
	w.player.position = Vector2(4210, 3125)
	w.player.entry_remaining = 0
	w.player.invulnerable = 0
	for model in ["RGM_79", "MS_09R"]:
		a.configure(session.default_config(model))
		a.set_deployment_pending(false)
		a.entry_remaining = 0
		a.position = Vector2(4080, 3000)
		a.velocity = Vector2(0, 460)
		a.facing = PI / 2
		w.ai.memory.clear()
		w.ai.clear_order(a.actor_id)
		var spin := 0.0
		var fires := 0
		for tick in 900:
			w.elapsed += 1.0 / 60
			w.path_budget = 10
			a.path_refresh -= 1.0 / 60
			a.sim_time += 1.0 / 60
			if tick % 3 == 0:
				w.spatial.rebuild(w.actors)
				w.ai.think(a)
				if w.commands.has(a.actor_id):
					w._apply_command(a, w.commands[a.actor_id])
					w.commands.erase(a.actor_id)
			if a.order_fire: fires += 1
			var last: float = a.facing
			a.motor.step(1.0 / 60)
			if tick > 420: spin += absf(angle_difference(last, a.facing))
		check(spin < TAU * 0.2 and fires > 60 and a.position.distance_to(w.player.position) < 180,
			"%s close combat turns %.3f fire ticks %d" % [model, spin / TAU, fires])
	a.configure(session.default_config("RGM_79"))
	for native in [false, true]:
		if native and a.motor.native_kernel == null: continue
		a.motor.use_native = native
		var low := dodge(a, 100)
		var high := dodge(a, 200)
		check(low > 0 and absf(high - 2 * low) < 0.1, "dodge native=%s distances=%.2f / %.2f" % [native, low, high])
	w.queue_free()
	await process_frame
	quit(failures)

func dodge(actor, speed: float) -> float:
	var config = actor.model.duplicate(true)
	config.unit.mobility.boostSpeed = speed
	config.unit.equipmentBoostSpeedPenalty = 0
	actor.motor.configure(config)
	actor.position = Vector2(3400, 3000)
	actor.velocity = Vector2.ZERO
	actor.facing = 0
	actor.in_space = true
	actor.shield_hp = 0
	actor.order_move = Vector2.ZERO
	actor.order_aim = Vector2.RIGHT
	actor.order_boost = false
	actor.abilities.evade_direction = Vector2.RIGHT
	actor.abilities.evasion = 0.7
	for tick in 42: actor.motor.step(1.0 / 60)
	return actor.position.x - 3400
