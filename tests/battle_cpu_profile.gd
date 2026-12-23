extends SceneTree
# godot --headless --fixed-fps 60 -s tests/battle_cpu_profile.gd [-- --15 | --100]
# Measures the synchronous world step and visible model callbacks, not render FPS.
# Run the same script against both checkouts. Compare the traces before timings.
const WARMUP := 60
const DEFAULT_SAMPLES := 180
const DT := 1.0/60.0

func _initialize() -> void:
	call_deferred("run")

func statistics(values: Array[float]) -> Dictionary:
	values.sort()
	var total := 0.0
	for v in values: total += v
	return {"mean_ms": total/values.size(), "p95_ms": values[ceili(values.size()*0.95)-1], "max_ms": values.back()}

func run() -> void:
	var session = root.get_node("Session")
	var samples := 540 if "--extended" in OS.get_cmdline_user_args() else DEFAULT_SAMPLES
	session.reset_formation()
	session.create_room()
	session.select_map("DENSE_FOREST")
	session.settings.particles = true
	session.settings.shadows = true
	var team_size := 50 if "--100" in OS.get_cmdline_user_args() else 25
	if "--15" in OS.get_cmdline_user_args(): team_size = 8
	session.room.team_size = team_size
	session.room.enemies = 7 if "--15" in OS.get_cmdline_user_args() else team_size
	for mode in ["idle", "move", "combat"]:
		seed(1818)
		var world = load("res://scripts/battle_world.gd").new()
		root.add_child(world)
		world.projectile_system.rng.seed = 1818
		world.part_debris.rng.seed = 1818
		world.camera.zoom = Vector2.ONE*0.4
		world.ai_enabled = mode == "combat"
		world.set_physics_process(false)
		if world.actors.size() != team_size+session.room.enemies:
			push_error("Unexpected battle size")
			quit(1)
			return
		for actor in world.actors:
			var i: int = actor.spawn_index
			actor.position = Vector2(2800 + 600*actor.team + (i%5)*95 - 190, 1800 + floori(i/5.0)*100)
			actor.set_deployment_pending(false)
			actor.invulnerable = 10000
			actor.visual.set_process(false)
		var step: Array[float] = []
		var poses: Array[float] = []
		var combined: Array[float] = []
		var sections: Dictionary
		var visible := 0
		var peak := 0
		var trace := 0
		var geometry := 0
		for tick in range(WARMUP+samples):
			await physics_frame
			if mode == "move":
				for actor in world.actors: actor.order_move = Vector2.DOWN if tick%120 < 60 else Vector2.UP
			if tick == WARMUP: sections = world.profile_totals.duplicate()
			world._physics_process(DT)
			# Entering the camera re-enables callbacks. Submit exactly once here.
			for actor in world.actors: actor.visual.set_process(false)
			var started := Time.get_ticks_usec()
			for actor in world.actors: actor.visual._process(DT)
			var cost := Time.get_ticks_usec()-started
			if tick < WARMUP: continue
			combined.append((world.physics_usec + cost)/1000.0)
			step.append(world.physics_usec/1000.0)
			poses.append(cost/1000.0)
			peak = maxi(peak, world.projectiles.size())
			for actor in world.actors:
				trace = hash([trace, actor.position, actor.facing, actor.hp, actor.shield_hp, actor.slot, actor.ammo])
				if not actor.presentation_active: continue
				visible += 1
				if tick%10 == 0:
					for layer in actor.visual.active_layers:
						var sprite: Sprite2D = actor.visual.sprites[layer.name]
						geometry = hash([geometry, layer.name, sprite.transform, sprite.frame, sprite.z_index])
			for shot in world.projectiles:
				trace = hash([trace, shot.position, shot.direction, shot.id])
		for key in sections:
			sections[key] = (world.profile_totals[key]-sections[key])/(samples*1000.0)
		print(JSON.stringify({"mode": mode, "ticks": samples, "units": world.actors.size(), "visible": float(visible)/samples,
			"peak_projectiles": peak, "trace": trace, "geometry": geometry, "combined": statistics(combined),
			"physics": statistics(step), "visual": statistics(poses), "physics_sections_ms": sections}))
		var loaded := 0
		var evaluated := 0
		var rigs := {}
		for actor in world.actors:
			var rig = actor.visual.battle_rig
			if rig == null or rigs.has(rig): continue
			rigs[rig] = true
			loaded += rig.offline_frames
			evaluated += rig.evaluated_frames
		print("MOTION cumulative offline=", loaded, " live=", evaluated, " native=", world.player.visual.native_layers != null)
		world.queue_free()
		await process_frame
		await process_frame
	quit()
