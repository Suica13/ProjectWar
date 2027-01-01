extends SceneTree

# Fail loudly if the machine silently runs a fallback during a C# benchmark.
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(reason)

func module(instance, name: String) -> void:
	check(not ClassDB.class_exists(name), "Legacy extension still registered " + name)
	var source: Script = instance.get_script() if instance != null else null
	check(source != null and source.resource_path == "res://scripts/battle_cs/%s.cs" % name, "Managed backend " + name)

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("TRAINING")
	session.room.team_size = 2
	session.room.enemies = 2
	for cycle in 3:
		var battle = load("res://scripts/battle_world.gd").new()
		root.add_child(battle)
		battle.set_physics_process(false)
		battle.ai_enabled = false
		var player = battle.player
		player.configure(session.default_config("RGM_79"))
		player.set_deployment_pending(false)
		var system = battle.projectile_system
		module(player.motor.native_kernel, "WarMotorKernel")
		module(player.state_kernel, "WarUnitState")
		module(player.arsenal.native_kernel, "WarWeaponController")
		module(player.visual.battle_rig.solver, "WarPoseSolver")
		module(player.visual.native_layers, "WarLayerBatch")
		module(system.native_query, "WarProjectileQuery")
		module(system.trails, "WarTrailBuffer")
		module(battle.simulation, "WarBattleSimulation")
		module(battle.spatial.native_grid, "WarBattleGrid")
		module(battle.ai.threat_field, "WarThreatField")
		module(battle.motion_space, "WarMotionSpace")
		if battle.fog_of_war != null:
			module(battle.fog_of_war._pass, "WarVisibilityPass")
		if not battle.headless_worker:
			module(battle.blade_trails.ribbons, "WarBladeRibbons")
			module(battle.propulsion_fx.streams, "WarExhaustStreams")
		for tick in 15:
			await physics_frame
			player.order_move = Vector2.RIGHT
			player.order_boost = tick < 5
			player.tick(1.0 / 60)
			player.visual.update_pose(1.0 / 60)
		check(player.velocity.is_finite() and player.visual.battle_frame != null, "Valid pose after reconfiguration")
		battle.queue_free()
		await process_frame
		await process_frame
	print("BACKEND mode=", "C#", " checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
