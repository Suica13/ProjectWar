extends SceneTree
## End-to-end RTS crowd benchmark. Use a fresh user directory and an actual
## renderer, not --headless. Example after --script res://tests/rts_battle_profile.gd
## -- --side=50 --rounds=5 --seconds=30 --cluster --mute-audio
## Omit --cluster for normal durability. --natural keeps original positions.
## --profile-stream also runs the existing host snapshot simulation.
## --touch-profile selects a 2400x1080 landscape viewport and touch HUD.
## --half-world exercises the existing pixel cap independently of the HUD.
## --verify-motion checks open movement against the engine on each step.
## A desktop renderer with touch controls does not measure phone performance.
## For repeatable work per draw, pass --fixed-fps 60 before --script and
## --fixed-steps=770 after --. Report throughput separately from live FPS.
const SEED := 1818
var side := 50
var rounds := 5
var seconds := 30
var fixed_steps := 0
var map_id := "NEWCITY_01"
var cluster := false
var natural := false
var night := false
var touch_profile := false
var half_world := false
var results := []
var bad := false

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--side="): side = clampi(arg.trim_prefix("--side=").to_int(),4,50)
		if arg.begins_with("--rounds="): rounds = clampi(arg.trim_prefix("--rounds=").to_int(),1,12)
		if arg.begins_with("--seconds="): seconds = clampi(arg.trim_prefix("--seconds=").to_int(),8,45)
		if arg.begins_with("--fixed-steps="): fixed_steps = clampi(arg.trim_prefix("--fixed-steps=").to_int(),120,5400)
		if arg.begins_with("--map="): map_id = arg.trim_prefix("--map=")
		if arg == "--cluster": cluster = true
		if arg == "--natural": natural = true
		if arg == "--night": night = true
		if arg == "--touch-profile": touch_profile = true
		if arg == "--half-world": half_world = true
	if DisplayServer.get_name() == "headless" or (natural and cluster):
		push_error("A renderer is required. Choose either --cluster or --natural.")
		quit(2)
		return
	call_deferred("run")

func run() -> void:
	seed(SEED)
	root.size = Vector2i(2400,1080) if touch_profile else Vector2i(1600,900)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var session = root.get_node("Session")
	session.save_path = "user://rts_benchmark.json"
	session.reset_formation()
	session.create_room()
	session.select_map(map_id)
	session.room.team_size = side
	session.room.enemies = side
	session.settings.particles = true
	session.settings.shadows = true
	session.settings.limitWorldPixels = half_world
	if touch_profile: session.settings.touch = "on"
	session.city.timeOfDay = "night" if night else "day"
	session.city.timeMode = "fixed"
	session.city.weather = "snow" if night else "clear"
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	screen.set_script(load("res://tests/profile_battle_screen.gd"))
	screen.process_mode = Node.PROCESS_MODE_DISABLED
	var load_start := Time.get_ticks_usec()
	root.add_child(screen)
	var world = screen.world
	var ready_at := Time.get_ticks_usec()
	var ratio := 0.0
	var slices := 0
	if "--defer-battle-warmup" not in OS.get_cmdline_user_args():
		while Time.get_ticks_usec() - ready_at < 1000000:
			ratio = world.prepare_deployment()
			slices += 1
			if ratio >= 1.0: break
			await process_frame
	print("ROSTER READY ", JSON.stringify({"load_ms":(ready_at-load_start)/1000.0,
		"warm_ms":(Time.get_ticks_usec()-ready_at)/1000.0, "slices":slices, "fraction":ratio,
		"pool":world.projectile_system.pool.size(), "textures":world.textures.size(),
		"effects":world.combat_fx.effect_specs.size(), "static":OS.get_static_memory_usage()}))
	screen.process_mode = Node.PROCESS_MODE_INHERIT
	world.projectile_system.rng.seed = SEED
	screen.selection_remaining = 0
	var baseline := Time.get_ticks_usec()
	var initial := PackedInt64Array()
	screen._deploy()
	for i in 180:
		await physics_frame
		if fixed_steps > 0:
			var now := Time.get_ticks_usec()
			initial.append(now - baseline)
			baseline = now
	if not initial.is_empty():
		var first := initial[0]
		initial.remove_at(0)
		initial.sort()
		print("INITIAL STEPS ", JSON.stringify({"deploy_ms": first / 1000.0,
			"p95_ms":initial[169] / 1000.0, "p99_ms":initial[177] / 1000.0,
			"max_ms":initial[-1] / 1000.0, "static":OS.get_static_memory_usage()}))
	while screen.intro_remaining > 0: await process_frame
	world.player.invulnerable = 10000
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	if touch_profile and (not screen.touch_mode or not screen.hud.get_node("MobileMapTools").visible):
		push_error("Touch benchmark is missing its in-battle controls")
		bad = true
	if screen.view_shrink != (2 if half_world else 1): bad = true
	if session.city.id != map_id or world.actors.size() != side*2: bad = true
	for cycle in rounds:
		if bad: break
		seed(SEED+cycle)
		world.projectile_system.rng.seed = SEED+cycle
		if not natural: group_units(world)
		await measure(screen,cycle)
	screen.queue_free()
	for i in 4: await process_frame
	if bad: push_error("Invalid roster, map, actor position or simulation")
	quit(3 if bad else 0)

func group_units(world) -> void:
	var used := {}
	for i in world.actors.size():
		var a = world.actors[i]
		if a.hp <= 0: continue
		a.hp = 99999999 if cluster else a.attributes.hp
		var cell = world.city.open_cell(Vector2(4200+a.team*650+(i%3)*90,2600+(i%6)*110))
		var chosen := open_slot(world.city.grid,cell,used)
		if chosen == Vector2i(-1,-1):
			bad = true
			return
		used[chosen] = true
		a.position = world.city.grid.get_point_position(chosen)
		a.path = PackedVector2Array()
		a.path_refresh = 0
		a.reset_physics_interpolation()

func open_slot(grid, center:Vector2i, used:Dictionary) -> Vector2i:
	for radius in 30:
		for x in range(-radius,radius+1):
			for y in range(-radius,radius+1):
				var cell := center + Vector2i(x,y)
				if grid.is_in_boundsv(cell) and not grid.is_point_solid(cell) and not used.has(cell): return cell
	return Vector2i(-1,-1)

func measure(screen, cycle:int) -> void:
	var world = screen.world
	var start := Time.get_ticks_usec()
	var previous := start
	var times := PackedInt64Array()
	var total := 0
	var visible := 0
	var shots := 0
	var calls: int = world.ai_updates
	var sim: float = world.elapsed
	var tick := Engine.get_physics_frames()
	var sections: Dictionary = world.profile_totals.duplicate()
	var draws := 0
	var trail_triangles := 0
	while draws < fixed_steps if fixed_steps > 0 else Time.get_ticks_usec()-start < seconds*1000000:
		await process_frame
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		draws += 1
		if fixed_steps > 0 and Engine.get_physics_frames()-tick != draws:
			push_error("Use --fixed-fps 60 with --fixed-steps. Expected one simulation tick per draw.")
			bad = true
			return
		if world.suspended or world.ended or bad:
			bad = true
			return
		# Warm up the first simulated second in fixed-step mode, or two real
		# seconds in live mode. Physics sections cover the whole round.
		var warmed := draws > 60 if fixed_steps > 0 else now-start > 2000000
		if warmed:
			total += now-previous
			times.append(now-previous)
			shots += world.projectiles.size()
			trail_triangles += world.blade_trails.submitted_triangles
			for actor in world.actors:
				if actor.presentation_active and actor.hp>0: visible += 1
		previous = now
	if times.is_empty() or world.elapsed <= sim:
		bad = true
		return
	var count := maxi(1,Engine.get_physics_frames()-tick)
	for key in sections: sections[key] = (world.profile_totals[key]-sections[key])/float(count)/1000.0
	times.sort()
	var frames := float(times.size())
	var elapsed: float = world.elapsed-sim
	var motion_counts: PackedInt64Array = world.motion_space.counts() if world.motion_space != null else PackedInt64Array([0,0,0])
	if motion_counts[2] or ("--verify-motion" in OS.get_cmdline_user_args() and motion_counts[0] == 0):
		push_error("Sweep check failed: " + str(motion_counts))
		bad = true
	var entry := {
		"touch":touch_profile,"half_world":half_world,"motion_checked":motion_counts[0],
		"motion_open":motion_counts[1],"motion_mismatches":motion_counts[2],
		"warmup":cycle == 0,"round":cycle,"map":map_id,"night":night,"window":root.size,
		"viewport":world.get_viewport_rect().size,"roster":world.actors.size(),"active":visible/frames,
		"cluster":cluster,"natural":natural,"avg_shots":shots/frames,"frames":times.size(),
		"avg_trail_triangles":trail_triangles/frames,"fixed_steps":fixed_steps,
		"p95_ms":times[floori((frames-1)*0.95)]/1000.0,"p99_ms":times[floori((frames-1)*0.99)]/1000.0,
		"sim_speed":elapsed*1000000/(previous-start),"ai_per_sim_s":(world.ai_updates-calls)/elapsed,
		"ms_per_tick":sections,"static_bytes":OS.get_static_memory_usage(),
		"battle_backend":{
			"unit_state":world.player.state_kernel != null,
			"weapons":world.player.arsenal.native_kernel != null,
			"movement":world.player.motor.native_kernel != null,
			"grid":world.spatial.native_grid != null
		}
	}
	if fixed_steps > 0:
		entry.steps_per_second = frames*1000000/total
	else:
		entry.fps = frames*1000000/total
	results.append(entry)
	print("CROWD STEPS " if fixed_steps > 0 else "CROWD FPS ",JSON.stringify(entry))
	var file := FileAccess.open("user://rts_profile.json",FileAccess.WRITE)
	if file == null: bad = true
	else: file.store_string(JSON.stringify(results,"\t"))
