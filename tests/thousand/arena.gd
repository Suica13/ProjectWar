extends Node
## Open arena.tscn and press F6, or use tools/benchmark_thousand.ps1.
const World = preload("res://tests/thousand/arena_world.gd")
const STAGES := ["baked", "rig", "pose", "motion", "fire", "ai", "equal_ai"]
const LABELS := ["整机合图", "静止分件", "骨骼动画", "移动与碰撞", "双向交火", "AI · 原预算", "AI · 等频"]
const SEED_VALUE := 132739
@export var populations := "100,200,300,500,1000"
@export var stages := "baked,rig,pose,motion,fire,ai,equal_ai"
@export_range(1, 600) var warmup_ticks := 30
@export_range(1, 3600) var measured_frames := 90
@export_range(0.0, 60.0) var live_seconds := 3.0
@export var capture := false
@export var probe := false
var out_dir := "user://thousand"
var rows: Array[Dictionary] = []
var banner: Label
var failed := false
var fixed := false
var options := PackedStringArray()

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		var value := arg.get_slice("=",1)
		match arg.get_slice("=",0):
			"--counts": populations = value
			"--stages": stages = value
			"--warm": warmup_ticks = value.to_int()
			"--frames": measured_frames = value.to_int()
			"--seconds": live_seconds = value.to_float()
			"--out": out_dir = value
			"--capture": capture = true
			"--probe": probe = true
		if arg in ["--classic-crowd","--classic-poses","--full-motor","--flush-all-hits","--lanes","--trace","--probe"]:
			options.append(arg)
	fixed = live_seconds == 0.0
	if DisplayServer.get_name() == "headless" or warmup_ticks < 1 or measured_frames < 1 or live_seconds < 0:
		push_error("Choose a graphical renderer and positive warmup/frame counts.")
		get_tree().quit(2)
		return
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	var background := ColorRect.new()
	background.color = Color("081f2ee8")
	background.size = Vector2(570, 34)
	layer.add_child(background)
	banner = Label.new()
	banner.position = Vector2(12, 4)
	banner.add_theme_color_override("font_color", Color("b6ebff"))
	banner.add_theme_font_size_override("font_size", 17)
	layer.add_child(banner)
	banner.text = "PROJECT WAR    /    千机同屏测试场    ·    准备中"
	call_deferred("_run")

func _run() -> void:
	out_dir = ProjectSettings.globalize_path(out_dir)
	if DirAccess.make_dir_recursive_absolute(out_dir) != OK:
		push_error("Cannot create " + out_dir)
		get_tree().quit(2)
		return
	Session.save_path = "user://thousand_session.json"
	Session.reset_formation()
	Session.formation[0] = Session.default_config("RGM_79", "machine_gun")
	Session.create_room()
	Session.room.merge({"team_size":1, "enemies":1, "player_team":0, "training":true,
		"duration":3600, "fog_of_war":false}, true)
	Session.settings.performanceStats = false
	Session.settings.particles = true
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	print("THOUSAND ", out_dir, "  ", RenderingServer.get_video_adapter_name())
	for count in populations.split(","):
		var n := count.to_int()
		if n < 2 or n > 1000 or n % 2 != 0:
			push_error("Expected an even population between 2 and 1000.")
			get_tree().quit(2)
			return
		for key in stages.split(","):
			var index := STAGES.find(key.strip_edges())
			if index < 0:
				push_error("Unknown stage " + key)
				get_tree().quit(2)
				return
			await _case(n, index)
			if failed:
				get_tree().quit(3)
				return
	print("THOUSAND DONE ", rows.size(), " samples. ", out_dir)
	get_tree().quit()

func _case(n: int, index: int) -> void:
	var tag := "%04d_%s" % [n, STAGES[index]]
	banner.text = "PROJECT WAR    /    %d 台    ·    %02d  %s    /    %s" % [
		n, index + 1, LABELS[index], "每帧一步" if fixed else "实时"]
	print("START ", tag)
	seed(SEED_VALUE)
	Session.select_map("TRAINING")
	for key in ["terraces", "ramps", "waterRegions"]: Session.city.erase(key)
	Session.settings.shadows = index >= World.Stage.MOTION
	var start := Time.get_ticks_usec()
	var world := World.new()
	world.population = n
	world.probe = probe
	world.stage = index
	add_child(world)
	world.projectile_system.rng.seed = SEED_VALUE
	var created := Time.get_ticks_usec()
	print("SPAWN ", tag, " ", (created-start)*0.001)
	if index == World.Stage.BAKED and not await world.bake():
		push_error("Blank preview")
		failed = true
		return
	while world.prepare_deployment(20000) < 1.0:
		await get_tree().process_frame
		if Time.get_ticks_usec() - created > 90000000:
			push_error("Warmup timed out")
			failed = true
			return
	await RenderingServer.frame_post_draw
	var prepared := Time.get_ticks_usec()
	print("WARM ", tag, " ", (prepared-created)*0.001)
	if "--trace" in OS.get_cmdline_user_args():
		world.trace = FileAccess.open(out_dir.path_join(tag+".csv"), FileAccess.WRITE)
		if world.trace == null:
			failed = true
			return
	world.running = true
	while world.steps < warmup_ticks: await RenderingServer.frame_post_draw
	var before := world.census()
	var phase_clock: float = world.actors[0].visual.clock
	print("MEASURE ", tag, " ", (Time.get_ticks_usec()-prepared)*0.001)
	# Exclude preparation, initial census, debug printing and screenshot readback.
	await RenderingServer.frame_post_draw
	var stats := await _sample(world)
	world.running = false
	if world.trace: world.trace.close()
	var after := world.census()
	var valid: bool = before.visible == n and after.visible == n and world.actors.size() == n and not world.ended
	if index >= World.Stage.POSE: valid = valid and after.animated == n and world.actors[0].visual.clock != phase_clock
	if index >= World.Stage.MOTION: valid = valid and after.moved > 0
	if index == World.Stage.FIRE: valid = valid and stats.fired > 0 and world.peak_rounds > 0
	if index >= World.Stage.AI:
		valid = valid and stats.decisions > 0 and (world.steps < 60 or world.emissions > 0)
	if fixed and stats.ticks != measured_frames: valid = false
	stats.merge({"units":n, "stage":STAGES[index], "valid":valid, "before":before, "after":after,
		"preload_ms":(prepared-created)*0.001, "emissions_total":world.emissions, "zoom":world.camera.zoom.x, "spawn_ms":(created-start)/1000.0,
		"weapons":[world.actors[0].weapon_data().id, world.actors[1].weapon_data().id],
		"max_projectiles":world.peak_rounds, "projectile_limit":world.projectile_system.LIMIT,
		"cap_events":world.blocked_by_cap, "managed":{"motor":world.player.motor.native_kernel != null,
			"weapons":world.player.arsenal.native_kernel != null, "motion":world.motion_space != null},
		"pool":world.projectile_system.pool.size(),
		"engine_static_mb":OS.get_static_memory_usage()/1048576.0})
	if capture:
		var error := get_viewport().get_texture().get_image().save_png(out_dir.path_join(tag+".png"))
		if error != OK: valid = false
	stats.valid = valid
	rows.append(stats)
	print("RESULT ", tag, " ", JSON.stringify(stats))
	var file := FileAccess.open(out_dir.path_join("measurements.json"), FileAccess.WRITE)
	if file == null:
		push_error("Cannot open output file")
		failed = true
		return
	file.store_string(JSON.stringify({"hardware":RenderingServer.get_video_adapter_name(),
		"os":OS.get_name(), "cpu":OS.get_processor_name(), "engine":Engine.get_version_info().string,
		"renderer":RenderingServer.get_current_rendering_driver_name(), "debug":OS.is_debug_build(),
		"width":get_window().size.x, "height":get_window().size.y, "physics_hz":Engine.physics_ticks_per_second,
		"options":options, "fixed":fixed, "warmup_ticks":warmup_ticks, "seed":SEED_VALUE, "samples":rows}, "\t"))
	file.close()
	if not valid:
		failed = true
		push_error("Invalid sample " + tag)
	world.queue_free()
	for i in 3: await get_tree().process_frame

func _sample(world: World) -> Dictionary:
	var costs := world.profile_totals.duplicate()
	var meters := world.meters.duplicate()
	var phys := world.tick_usec
	var first_step := world.steps
	var first_ai := world.ai_updates
	var first_plans := world.ai_plans
	var first_emit := world.emissions
	var times := PackedFloat64Array()
	var rid := get_viewport().get_viewport_rid()
	var calls := 0.0
	var gpu := 0.0
	var cpu := 0.0
	var projectiles := 0
	var start := Time.get_ticks_usec()
	var last := start
	while true:
		if fixed and times.size() >= measured_frames: break
		if not fixed and times.size() >= 10 and last-start >= live_seconds * 1000000.0: break
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		times.append((now - last) * 0.001)
		last = now
		calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid)
		projectiles += world.projectiles.size()
	var frames := times.size()
	var seconds := (last-start) * 0.000001
	var ticks := world.steps - first_step
	var decisions := world.ai_updates - first_ai
	var plans := world.ai_plans - first_plans
	for key in costs:
		costs[key] = (world.profile_totals[key] - costs[key]) * 0.001 / maxi(1, ticks)
	if probe:
		for key in meters:
			var samples := frames if key in ["pose_submit", "plates"] else maxi(1, ticks)
			meters[key] = (world.meters[key] - meters[key]) * 0.001 / samples
	else:
		meters.clear()
	times.sort()
	return {"probe_ms":meters, "frames":frames, "ticks":ticks, "wall_seconds":seconds, "frames_per_second":frames/seconds,
		"ticks_per_second":ticks/seconds, "mean_ms":seconds * 1000.0 / frames,
		"p95_ms":times[ceili(frames * 0.95)-1], "p99_ms":times[ceili(frames * 0.99)-1],
		"tick_ms":(world.tick_usec-phys)*0.001/maxi(1,ticks), "per_tick_ms":costs,
		"render_cpu_ms":cpu/frames, "gpu_ms":gpu/frames, "draw_calls":calls/frames,
		"fired":world.emissions-first_emit, "rounds_mean":float(projectiles)/frames,
		"ai_calls":decisions, "decisions":plans, "ai_hz":plans * float(Engine.physics_ticks_per_second) / maxi(1,ticks) / (world.population-1),
		"ai_calls_hz":decisions * float(Engine.physics_ticks_per_second) / maxi(1,ticks) / (world.population-1)}
