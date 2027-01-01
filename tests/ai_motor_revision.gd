extends SceneTree
## Run identical inputs on a player and a bot, including corrections,
## heat edges and special actions. Compare isolated prediction to the
## authoritative batch using a nonzero roster index and no collision pairs.
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok: return
	if failures < 5: push_error(label)
	failures += 1

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("TRAINING")
	session.room.team_size = 1
	session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled = false
	var a = world.player
	var b = world.actors[1]
	var space = preload("res://scripts/core/battle_backend.gd").required("WarMotionSpace")
	var selected := PackedInt32Array([1])
	if a.motor.native_kernel == null or b.motor.native_kernel == null:
		push_error("AI motor parity requires a managed build")
		quit(1)
		return
	for unit in ["RGM_79", "MS_09", "Type61", "FF_B2"]:
		for actor in [a,b]:
			actor.configure(session.default_config(unit))
			actor.set_deployment_pending(false)
		await physics_frame
		for actor in [a,b]:
			actor.collision_layer = 0
			actor.collision_mask = 0
			actor.position = Vector2(4000,3000)
			actor.velocity = Vector2.ZERO
			actor.facing = 0
		world.spatial.rebuild(world.actors)
		for frame in 620:
			var player_before: int = a.motor.native_kernel.steps()
			var bot_before: int = b.motor.native_kernel.steps()
			for actor in [a,b]:
				actor.order_move = Vector2.from_angle(frame * 0.13) if frame % 90 < 70 else Vector2.ZERO
				actor.order_aim = Vector2.from_angle(frame * 0.03)
				actor.order_boost = frame % 130 < 74
				actor.order_guard = frame % 180 > 142
				actor.order_scoped = frame % 31 > 26
				actor.in_space = frame >= 130 and frame < 260
				actor.submerged = frame >= 260 and frame < 390
				actor.terrain_kind = "forest" if frame >= 390 else "ground"
				actor.abilities.flying = frame >= 410 and frame < 475
				actor.abilities.active = {"type":"fullboost","boostConsumptionMultiplier":0.5} if frame >= 480 and frame < 520 else {}
				actor.burn_remaining = 1.0 if frame % 120 < 36 else 0.0
				actor.stun_remaining = 0.1 if frame % 130 == 58 else 0.0
				if frame == 9: actor.boost_heat = actor.motor.boost_capacity - 0.0001
				if frame == 113: actor.boost_heat = 0.0
				if unit == "RGM_79":
					if frame == 129:
						actor.clash = {"remaining": 0.1}
						actor.boosting = true
					if frame == 130: actor.motor.boost_cooldown = 0
					if frame == 131: actor.clash = {}
				if frame == 560: actor.knockback = Vector2(70, 0)
			a.motor.step(1.0 / 60)
			space.move_roster(world.spatial.native_grid, selected, 1.0 / 60)
			var tag := "%s/%d" % [unit,frame]
			check(a.velocity == b.velocity and a.position == b.position and a.facing == b.facing, "motion " + tag)
			check(a.boost_heat == b.boost_heat and a.boosting == b.boosting and a.boost_exhausted == b.boost_exhausted, "fuel " + tag)
			check(a.motor.boost_age == b.motor.boost_age and a.motor.boost_cooldown == b.motor.boost_cooldown and a.motor.boost_held == b.motor.boost_held, "timers " + tag)
			check(a.motor.foot_clock == b.motor.foot_clock and a.guarding == b.guarding and a.visual.moving == b.visual.moving, "presentation " + tag)
			check(a.motor.native_kernel.steps() == player_before + 1, "player step " + tag)
			check(b.motor.native_kernel.steps() == bot_before + 1, "bot step " + tag)
			check(a.boost_heat >= 0 and a.boost_heat <= a.motor.boost_capacity, "fuel bounds " + tag)
			if unit == "RGM_79":
				if frame == 0:
					check(is_equal_approx(a.boost_heat, (a.motor.boost_start_use + a.motor.boost_use / 60.0) * 1.25), "burning ignition")
				if frame == 9: check(a.boost_exhausted and not a.boosting and a.motor.boost_cooldown == 0.1, "overheat")
				if frame == 10: check(is_equal_approx(a.boost_heat, a.motor.boost_capacity - a.motor.boost_overheat_recover / 60.0), "cooling")
				if frame == 113: check(a.boost_heat == 0 and not a.boost_exhausted, "zero heat correction")
				if frame == 129: check(not a.boosting and a.motor.boost_cooldown == 0.1, "release during clash stops boost")
				if frame == 130: check(not a.boosting and a.boost_heat == 0.0, "clash vetoes fresh boost after release")
				if frame == 560: check(a.velocity == Vector2(70,0), "recoil overrides steering")
	check(a.motor.native_kernel.steps() == b.motor.native_kernel.steps(), "identical submission counts")
	check(space.row_counts()[0] == 4 * 620, "one submitted row per paired step")
	print("AI MOTOR checks=",checks," failures=",failures," submissions=",b.motor.native_kernel.steps())
	world.queue_free()
	await process_frame
	quit(1 if failures else 0)
