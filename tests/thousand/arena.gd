extends Node
## Open arena.tscn and press F6, or use tools/benchmark_thousand.ps1.
const World = preload("res://tests/thousand/arena_world.gd")
const STAGES := ["baked", "rig", "pose", "motion", "fire", "ai", "equal_ai"]
const LABELS := ["整机合图", "静止分件", "骨骼动画", "移动与碰撞", "双向交火", "AI · 原预算", "AI · 等频"]
const SEED_VALUE := 132739
@export_enum("ms", "tanks") var roster := "ms"
@export_range(0, 4000) var extra_margin := 0
const ALL_COUNTS := "100,200,300,500,1000"
const ALL_STAGES := "baked,rig,pose,motion,fire,ai,equal_ai"
@export var populations := ALL_COUNTS
@export var stages := ALL_STAGES
@export_range(1, 600) var warmup_ticks := 30
@export_range(1, 3600) var measured_frames := 90
@export_range(0.0, 60.0) var live_seconds := 3.0
@export var fronts := false
@export var capture := false
@export var probe := false
var out_dir := "user://thousand"
var rows: Array[Dictionary] = []
var banner: Label
var failed := false
var fixed := false
var frame_cap := 0
var options := PackedStringArray()

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		var value := arg.get_slice("=",1)
		match arg.get_slice("=",0):
			"--roster": roster = value.to_lower()
			"--margin": extra_margin = value.to_int()
			"--counts": populations = value
			"--stages": stages = value
			"--warm": warmup_ticks = value.to_int()
			"--frames": measured_frames = value.to_int()
			"--frame-cap": frame_cap = maxi(0, value.to_int())
			"--seconds": live_seconds = value.to_float()
			"--out": out_dir = value
			"--capture": capture = true
			"--fronts": fronts = true
			"--probe": probe = true
		if arg in ["--individual-draw","--no-unit-batch","--no-rig-budget","--local-leds","--classic-poses","--lanes","--trace","--probe","--sections","--profile-motion","--verify-motion","--audit-loop-sampling","--no-baked-bodies","--field-wall","--full-rays"]:
			options.append(arg)
	if fronts:
		if stages == ALL_STAGES: stages = "equal_ai"
		if populations == ALL_COUNTS: populations = "200" if roster == "tanks" else "100"
		if not options.has("--fronts"): options.append("--fronts")
	fixed = live_seconds == 0.0
	if roster not in ["ms","tanks"] or extra_margin < 0:
		push_error("Expected --roster=ms|tanks and nonnegative --margin.")
		get_tree().quit(2)
		return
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
	# Release hides WIP vehicles in the playable catalog. Opt in to the two
	# imported definitions in this isolated test process only, before asking
	# Session for the loadouts. Missing IDs must not fall back to the GM.
	if roster == "tanks":
		var data: Dictionary = preload("res://scripts/core/unit_resources.gd").resolve(
			JSON.parse_string(FileAccess.get_file_as_string("res://data/catalog.json")))
		for entry in data.units:
			if entry.id in ["Type61A5", "MTank"] and not Catalog.index.has(entry.id):
				Catalog.index[entry.id] = entry
		for id in ["Type61A5", "MTank"]:
			if not Catalog.index.has(id):
				push_error("Missing tank definition: " + id)
				get_tree().quit(2)
				return
	Session.reset_formation()
	Session.formation[0] = Session.default_config("Type61A5") if roster == "tanks" else Session.default_config("RGM_79", "machine_gun")
	Session.create_room()
	Session.room.merge({"team_size":1, "enemies":1, "player_team":0, "training":true,
		"duration":3600, "fog_of_war":false}, true)
	Session.settings.performanceStats = false
	Session.settings.particles = true
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = frame_cap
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
	if fronts:
		if index < World.Stage.MOTION or n > 200:
			push_error("Use --fronts with motion, fire, ai or equal_ai and up to 200 units.")
			failed = true
			return
		banner.text = "PROJECT WAR    /    %d 台    ·    %s    /    %s" % [n, "装甲部队" if roster == "tanks" else "机动部队", LABELS[index]]
	print("START ", tag)
	seed(SEED_VALUE)
	Session.select_map("TRAINING")
	for key in ["terraces", "ramps", "waterRegions"]: Session.city.erase(key)
	Session.settings.shadows = index >= World.Stage.MOTION
	var start := Time.get_ticks_usec()
	var world := World.new()
	world.fronts = fronts
	world.population = n
	world.extra_margin = extra_margin
	if roster == "tanks": world.enemy_loadout = Session.default_config("MTank")
	world.probe = probe
	world.section_probe = "--sections" in options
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
		# Warm-up is time-budgeted. Start fixed traces at a common phase so
		# different load speeds don't change which rigs sample on tick one.
		if fixed:
			while Engine.get_physics_frames() % 120 != 0:
				await RenderingServer.frame_post_draw
			print("TRACE START physics=", Engine.get_physics_frames())
		world.trace = FileAccess.open(out_dir.path_join(tag+".csv"), FileAccess.WRITE)
		if world.trace == null:
			failed = true
			return
	if fronts: print("FRONTS START frame=", Engine.get_frames_drawn(), " zoom=", world.camera.zoom)
	world.running = true
	while world.steps < warmup_ticks: await RenderingServer.frame_post_draw
	var before := world.census()
	print("MEASURE ", tag, " ", (Time.get_ticks_usec()-prepared)*0.001)
	# Exclude preparation, initial census, debug printing and screenshot readback.
	await RenderingServer.frame_post_draw
	var visited: int = world.simulation.poses_visited
	var drawn: int = world.simulation.poses_drawn
	var stats := await _sample(world)
	stats["rts"] = {"batches": world.simulation.system_batches, "moving": world.simulation.moving_rows,
		"grouped": world.simulation.grouped_rows, "widest": world.simulation.largest_batch,
		"weapon_rows": world.spatial.native_grid.weapon_rows_scheduled,
		"requests": world.spatial.native_grid.weapon_requests_scheduled, "drive_orders": world.simulation.buffered_orders}
	var ballistic = world.projectile_system.native_query
	if ballistic != null:
		stats.rts.merge({"segments":ballistic.batched_segments, "retained":ballistic.reused_segments,
			"traced":ballistic.traced_segments, "published":ballistic.flight_publications, "direct":ballistic.direct_events,
			"flight_seeds":ballistic.flight_seeds, "elevated":ballistic.elevated_seeds,
			"shield_stops":ballistic.shield_stops, "wall_stops":ballistic.wall_stops,
			"exact_stops":ballistic.exact_stops, "pool_misses":ballistic.pool_misses,
			"reordered":ballistic.order_changes})
	if world.motion_space != null:
		var motors = world.motion_space.row_counts()
		stats.rts["motor_rows"] = motors[0]
		stats.rts["parallel_rows"] = motors[1]
		stats.rts["revised_motor_rows"] = motors[2]
		stats.rts["worker_batches"] = world.spatial.native_grid.worker_batches
	stats["pose_visits"] = world.simulation.poses_visited - visited
	stats["deferred_draws"] = world.deferred_draws
	stats["pose_samples"] = world.simulation.poses_drawn - drawn
	world.running = false
	if world.trace: world.trace.close()
	var after := world.census()
	if fronts: print("FRONTS END frame=", Engine.get_frames_drawn())
	var valid: bool = before.visible == n and after.visible == n and world.actors.size() == n and not world.ended
	if index >= World.Stage.POSE: valid = valid and after.animated == n and stats.animation.advanced
	if index >= World.Stage.MOTION: valid = valid and after.moved > 0
	if index == World.Stage.FIRE: valid = valid and stats.fired > 0 and world.peak_rounds > 0
	if index >= World.Stage.AI:
		valid = valid and stats.decisions > 0 and (world.steps < 60 or world.emissions > 0)
	if fixed and stats.ticks != measured_frames: valid = false
	if stats.get("valid", true) == false: valid = false
	stats.merge({"units":n, "stage":STAGES[index], "valid":valid, "before":before, "after":after,
		"preload_ms":(prepared-created)*0.001, "emissions_total":world.emissions, "zoom":world.camera.zoom.x, "spawn_ms":(created-start)/1000.0,
		"weapons":[world.actors[0].weapon_data().id, world.actors[1].weapon_data().id],
		"max_projectiles":world.peak_rounds, "projectile_limit":world.projectile_system.LIMIT,
		"cap_events":world.blocked_by_cap, "managed":{"motor":world.player.motor.native_kernel != null,
			"weapons":world.player.arsenal.native_kernel != null, "motion":world.motion_space != null},
		"pool":world.projectile_system.pool.size(), "committed_moves":world.simulation.committed_moves, "far_candidates":world.rig_bands.count(2),
		"engine_static_mb":OS.get_static_memory_usage()/1048576.0})
	stats["workers"] = {}
	if world.unit_batch != null:
		stats.workers["layers"] = _work_sample(world.unit_batch.composition_work())
		stats["batch"] = {"rigs":world.unit_batch.units, "parts":world.unit_batch.instances,
			"snapshots":world.unit_batch.snapshots, "stable_layout":world.unit_batch.stable_submissions,
			"unchanged_rigs":world.unit_batch.unchanged_rigs,
			"planes":world.unit_batch.draws, "plane_uploads":world.unit_batch.uploads,
			"pose_hits":world.unit_batch.pose_hits, "pose_misses":world.unit_batch.pose_misses,
			"deferred_updates":world.unit_batch.deferred_updates,
			"baked_cells":world.unit_batch.baked_cells, "baked_pages":world.unit_batch.baked_pages,
			"spare_poses":world.simulation.spare_poses, "budget_frames":world.simulation.budget_frames, "streamed_frames":world.unit_batch.streamed_frames, "baked_draws":world.unit_batch.baked_draws, "total_baked_draws":world.unit_batch.total_baked_draws, "saved_parts":world.unit_batch.saved_parts,
			"trails":world.projectile_system.trails.visible_trails, "trail_draws":world.projectile_system.trails.trail_draws,
			"rounds":world.projectile_system.trails.visible_rounds,"round_draws":world.projectile_system.trails.round_draws,
			"leds":world.sensor_batch.batched if world.sensor_batch else 0,
			"light_planes":world.sensor_batch.draws if world.sensor_batch else 0}
	var flags := OS.get_cmdline_user_args()
	if n < World.UNIT_BATCH_MIN or "--individual-draw" in flags or "--no-unit-batch" in flags:
		if world.unit_batch != null or world.sensor_batch != null:
			push_error("Unexpected unit batch in individual draw mode")
			valid = false
	elif index >= World.Stage.POSE \
			and not "--no-unit-atlas" in flags and not "--script-layers" in flags:
		if world.unit_batch == null or stats.batch.rigs <= 0 or stats.batch.planes <= 0 or stats.batch.parts <= stats.batch.planes:
			push_error("Visible rigs did not reach the shared atlas renderer")
			valid = false
	var state_steps := 0
	var motor_steps := 0
	var weapon_steps := 0
	stats.rts["threat_reads"] = world.ai.threat_field.sampled_rows
	stats.rts["private_banks"] = 0
	stats.rts["private_queues"] = 0
	stats.rts["triggers"] = 0
	stats.rts["special"] = 0
	stats.rts["sockets"] = 0
	for unit: WarCombatActor in world.actors:
		state_steps += int(unit.state_kernel.simulation_steps)
		motor_steps += int(unit.motor.native_kernel.steps())
		weapon_steps += int(unit.arsenal.native_kernel.steps())
		if unit.arsenal.native_kernel.exposed_columns == 0: stats.rts.private_banks += 1
		if not unit.arsenal.native_kernel.published_jobs: stats.rts.private_queues += 1
		stats.rts.triggers += unit.arsenal.native_kernel.native_triggers
		stats.rts.special += unit.arsenal.native_kernel.scripted_triggers
		stats.rts.sockets += unit.visual.timeline.socket_samples
	stats.simulation_steps = {"state":state_steps, "motor":motor_steps, "weapons":weapon_steps}
	if index >= World.Stage.MOTION:
		var kernel = world.spatial.native_grid
		stats.workers["weapons"] = _work_sample(kernel.weapon_work())
		stats["prepared"] = {"searches":kernel.searches_prepared,"parallel":kernel.parallel_searches,
			"used":kernel.searches_used, "weapon_slots":kernel.weapon_slots_prepared,
			"weapons_used":kernel.weapon_slots_applied}
		if world.motion_space != null:
			stats.workers["sweeps"] = _work_sample(world.motion_space.sweep_work())
			var scan: PackedInt64Array = world.motion_space.sweep_counts()
			stats["prepared"].merge({"reused":scan[0],"confirmed":scan[1],"sweeps":scan[2],
				"outliers":scan[3],"worker_steps":scan[4]})
			var sweeps: PackedInt64Array = world.motion_space.counts()
			var motion: PackedInt64Array = world.motion_space.batch_counts()
			stats["motion"] = {"sweeps":sweeps[0], "clear":sweeps[1], "differences":sweeps[2],
				"snapshot_reads":motion[0], "server_reads":motion[1], "position_commits":motion[2], "mask_reads":motion[3]}
			if "--verify-motion" in flags and (sweeps[2] != 0 or sweeps[0] <= 0 or sweeps[1] <= 0):
				push_error("Movement verification failed or did not run")
				valid = false
		if index == World.Stage.EQUAL_AI and n >= 100:
			if stats.rts.grouped == 0 or stats.rts.widest < 8 or stats.rts.motor_rows != stats.rts.weapon_rows or stats.rts.moving != stats.rts.motor_rows:
				push_error("The live simulation did not feed complete movement and weapon batches")
				valid = false
		valid = valid and state_steps >= stats.ticks * n and world.simulation.committed_moves >= stats.ticks * n
	if capture:
		var error := get_viewport().get_texture().get_image().save_png(out_dir.path_join(tag+".png"))
		if error != OK: valid = false
	var lineup := {}
	for unit: WarCombatActor in world.actors:
		var key: String = unit.model.unit.id
		lineup[key] = int(lineup.get(key, 0)) + 1
	stats["lineup"] = lineup
	if roster == "tanks" and (lineup.get("Type61A5", 0) * 2 != n or lineup.get("MTank", 0) * 2 != n):
		push_error("Unexpected tank roster " + str(lineup))
		valid = false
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
		"renderer":RenderingServer.get_current_rendering_driver_name(),
		"physics_2d":ProjectSettings.get_setting("physics/2d/physics_engine"),
		"threaded_2d":ProjectSettings.get_setting_with_override("physics/2d/run_on_separate_thread"), "debug":OS.is_debug_build(),
		"width":get_window().size.x, "height":get_window().size.y, "physics_hz":Engine.physics_ticks_per_second,
		"options":options, "max_fps":Engine.max_fps, "roster":roster, "extra_margin":extra_margin, "fixed":fixed, "warmup_ticks":warmup_ticks, "seed":SEED_VALUE, "samples":rows}, "\t"))
	file.close()
	if not valid:
		failed = true
		push_error("Invalid sample %s, before=%s after=%s ended=%s animation=%s decisions=%d captured=%s" % [
			tag, before, after, world.ended, stats.animation, stats.decisions, capture])
	world.queue_free()
	for i in 3: await get_tree().process_frame

func _sample(world: World) -> Dictionary:
	var previous := world.timing.duplicate() if world.section_probe else {}
	if world.section_probe:
		world.tick_costs.clear()
		world.slowest.clear()
		world.spatial.native_grid.begin_sections()
	var heap: PackedInt64Array
	if world.section_probe: heap = world.spatial.native_grid.managed_counters()
	var costs := world.profile_totals.duplicate()
	var meters := _meters(world)
	var phys := world.tick_usec
	var outside := world.outside_usec
	# A stagger resets the clip clock. Its two endpoints can match even
	# though animation advanced. Witness a change during the sample.
	var visual = world.actors[0].visual
	var phase_clock: float = visual.clock
	var first_change := -1
	var first_step := world.steps
	var sim = world.simulation
	var published: int = sim.published_steps
	var merged: int = sim.coalesced_steps
	var first_ai := world.ai_updates
	var first_plans := world.ai_plans
	var first_emit := world.emissions
	var times := PackedFloat64Array()
	var frame_counts := PackedInt32Array([0, 0, 0])
	var frame_costs := PackedFloat64Array([0, 0, 0])
	var prior_tick := first_step
	var late := 0
	var rid := get_viewport().get_viewport_rid()
	var calls := 0.0
	var gpu := 0.0
	var cpu := 0.0
	var projectiles := 0
	var phases = null
	if world.section_probe:
		phases = preload("res://tests/thousand/frame_timing.gd").new()
		add_child(phases)
		phases.reset(world)
	var late_by_steps := PackedInt32Array([0,0,0])
	var start := Time.get_ticks_usec()
	var last := start
	while true:
		if fixed and times.size() >= measured_frames: break
		if not fixed and times.size() >= 10 and last-start >= live_seconds * 1000000.0: break
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		var duration := (now - last) * 0.001
		times.append(duration)
		if first_change < 0 and visual.clock != phase_clock: first_change = world.steps - first_step
		var tier := mini(world.steps - prior_tick, 2)
		if phases != null: phases.collect(last, now, tier, world)
		frame_counts[tier] += 1
		frame_costs[tier] += duration
		prior_tick = world.steps
		if duration > 1000.0 / 120.0:
			late += 1
			late_by_steps[tier] += 1
		last = now
		calls += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid)
		projectiles += world.projectiles.size()
	var frames := times.size()
	var heap_cost := {}
	if world.section_probe:
		var final: PackedInt64Array = world.spatial.native_grid.managed_counters()
		heap_cost = {"allocated_bytes":final[0]-heap[0],"pause_ms":(final[1]-heap[1])*0.0001,
			"collections":[final[2]-heap[2],final[3]-heap[3],final[4]-heap[4]]}
	var seconds := (last-start) * 0.000001
	# Some ANGLE drivers return an invalid timestamp after a disjoint query.
	# A mean GPU frame longer than the entire measurement is not a usable sample.
	if not is_finite(gpu) or gpu < 0 or gpu / frames > seconds * 1000.0: gpu = 0.0
	var ticks := world.steps - first_step
	var decisions := world.ai_updates - first_ai
	var plans := world.ai_plans - first_plans
	for key in costs:
		costs[key] = (world.profile_totals[key] - costs[key]) * 0.001 / maxi(1, ticks)
	if probe:
		var end_meters := _meters(world)
		for key in meters:
			var samples := frames if key in ["pose_submit", "plates"] else maxi(1, ticks)
			meters[key] = (end_meters[key] - meters[key]) * 0.001 / samples
	else:
		meters.clear()
	times.sort()
	var stats := {"heap":heap_cost, "probe_ms":meters, "frames":frames, "ticks":ticks, "wall_seconds":seconds, "frames_per_second":frames/seconds,
		"ticks_per_second":ticks/seconds, "mean_ms":seconds * 1000.0 / frames,
		"frames_by_steps":Array(frame_counts), "total_ms_by_steps":Array(frame_costs),
		"late_120_by_steps":Array(late_by_steps), "late_120":late, "p50_ms":times[ceili(frames * 0.5)-1], "p95_ms":times[ceili(frames * 0.95)-1], "p99_ms":times[ceili(frames * 0.99)-1],
		"tick_ms":(world.tick_usec-phys)*0.001/maxi(1,ticks), "per_tick_ms":costs,
		"render_cpu_ms":cpu/frames, "gpu_ms":gpu/frames, "draw_calls":calls/frames,
		"fired":world.emissions-first_emit, "rounds_mean":float(projectiles)/frames,
		"ai_calls":decisions, "decisions":plans, "ai_hz":plans * float(Engine.physics_ticks_per_second) / maxi(1,ticks) / (world.population-1),
		"ai_calls_hz":decisions * float(Engine.physics_ticks_per_second) / maxi(1,ticks) / (world.population-1)}

	stats["animation"] = {"start":phase_clock,"end":visual.clock,"advanced":first_change >= 0,
		"first_change_step":first_change,"clip":visual.state_clip}
	if world.section_probe:
		heap_cost["main_thread_bytes"] = world.spatial.native_grid.section_allocations()
		costs["outside_simulation"] = (world.outside_usec - outside) * 0.001 / maxi(1, ticks)
		stats["sections_ms"] = _sections(world, previous, stats)
		var costs_us := world.tick_costs
		if not costs_us.is_empty():
			costs_us.sort()
			stats["tick_p95_ms"] = costs_us[ceili(costs_us.size()*0.95)-1]*0.001
			stats["tick_p99_ms"] = costs_us[ceili(costs_us.size()*0.99)-1]*0.001
			stats["peak_tick"] = world.slowest
		stats["frame_phases_ms"] = phases.report()
		stats["view_steps"] = {"published":sim.published_steps - published,
			"consumed":sim.presented_steps - published, "merged":sim.coalesced_steps - merged}
		if world.stage >= World.Stage.MOTION and (sim.published_steps - published != ticks or sim.presented_steps != sim.published_steps):
			stats.valid = false
			push_error("Incomplete simulation to view handoff")
		phases.queue_free()
	return stats

# Values are measured over the same window. Return disjoint contributions in
# milliseconds per *drawn frame*. Do not add GPU time or the nested probe data.
func _sections(world: World, previous: Dictionary, stats: Dictionary) -> Dictionary:
	var native: Dictionary = world.spatial.native_grid.end_sections()
	var physics := {}
	var display := {}
	var frame_count: int = stats.frames
	var part: Dictionary = stats.per_tick_ms
	var weight: float = float(stats.ticks) / frame_count
	for key in part:
		physics[key] = part[key] * weight
	for key in world.timing:
		display[key] = (world.timing[key] - previous[key]) * 0.001 / frame_count
	for key in native: native[key] /= frame_count
	for key in ["blade", "propulsion", "environment"]:
		physics[key] -= display["idle_" + key]
	for key in ["reinforcements", "index_prepare", "decisions", "index_finish"]:
		physics[key] = native.get(key, 0.0)
		physics.ai -= physics[key]
	for key in ["view_latch", "admit", "actions", "move_prepare", "move_solve", "move_commit", "heights",
			"weapon_prepare", "fire_rows", "animation"]:
		physics[key] = native.get(key, 0.0)
		physics.actors -= physics[key]
	for key in ["melee", "flight", "strategic"]:
		physics[key] = native.get(key, 0.0)
		physics.projectiles -= physics[key]
	# Nested calls are subtracted from their parent once. In the two rifle
	# arena each emission originates in FireRows and each impact in flight.
	physics.emission = display.emission - display.swing
	physics.swing = display.swing - display.interception
	physics.interception = display.interception
	display.erase("swing")
	display.erase("interception")
	physics.fire_rows -= display.emission
	display.erase("emission")
	for key in ["hit", "grid", "flight_staging"]:
		physics[key] = display[key]
		physics.flight -= display[key]
		display.erase(key)
	var sim_ms: float = stats.tick_ms * weight
	physics.other_tick = sim_ms
	for key in physics:
		if key != "other_tick": physics.other_tick -= physics[key]
	display.idle -= display.roster + display.idle_blade + display.idle_propulsion + display.idle_environment
	display.layers = native.get("layers", 0.0)
	display.roster -= display.layers
	for key in ["view_capture", "view_compose", "view_upload"]:
		display[key] = native.get(key, 0.0)
		display.layers -= display[key]
	var outside: float = stats.mean_ms - sim_ms
	for key in display: outside -= display[key]
	return {"physics":physics, "display":display, "outside":outside}

func _meters(world) -> Dictionary:
	var result: Dictionary = world.meters.duplicate()
	if probe:
		for actor in world.actors:
			result.motor += actor.state_kernel.motor_usec
			result.animation_clock += actor.state_kernel.animation_usec
			result.abilities += actor.state_kernel.abilities_usec
			result.weapons += actor.state_kernel.weapon_usec
	return result

# Cumulative over the full scene, including warmup. A delayed task reclaimed
# by the scene thread must not be reported as parallel work.
func _work_sample(counts: PackedFloat64Array) -> Dictionary:
	return {"worker":int(counts[0]), "reclaimed":int(counts[1]),
		"worker_ms":counts[2], "wait_ms":counts[3]}
