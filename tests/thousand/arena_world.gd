extends WarBattleWorld
## Only this scene can exceed the room cap. The actual tick remains WarBattleWorld's.
enum Stage { BAKED, RIG, POSE, MOTION, FIRE, AI, EQUAL_AI }

var population := 100
var fronts := false
var enemy_loadout: Dictionary
var extra_margin := 0
var stage := Stage.BAKED
var running := false
var trace: FileAccess
var midpoint := Vector2.ZERO
var steps := 0
var probe := false
var meters := {"motor":0, "weapons":0, "abilities":0, "animation_clock":0, "pose_submit":0, "plates":0, "fire":0}
var blocked_by_cap := 0
var emissions := 0
var ai_plans: int:
	get: return spatial.native_grid.decisions_issued
var peak_rounds := 0
var tick_usec := 0
# Wall time outside WarBattleSimulation.advance includes base guns, radar,
# vision and engine audio. Keep it separate from weapon and projectile ticks.
var outside_usec := 0
var batches: Array[MultiMeshInstance2D] = []
var anchors := PackedVector2Array()

# Optional timing boundaries. The arena calls the actual battle systems and
# snapshots cumulative counters outside the frame interval. Physics may submit
# effects too, so keep the two sets of presentation time separate.
var section_probe := false
var timing := {"idle":0, "idle_blade":0, "idle_propulsion":0,
	"idle_environment":0, "roster":0, "emission":0, "hit":0, "grid":0,
	"swing":0, "interception":0, "flight_staging":0, "projectile_draw":0, "projectile_idle":0}

class MeteredShots extends "res://scripts/components/projectile_system.gd":
	var totals: Dictionary

	func melee(actor, direction: Vector2, weapon: Dictionary) -> void:
		var t := Time.get_ticks_usec()
		super.melee(actor, direction, weapon)
		totals.swing += Time.get_ticks_usec() - t

	func _intercept_melee(team: int, origin: Vector2, reach: float, direction := Vector2.ZERO, half_arc := -1.0) -> void:
		var t := Time.get_ticks_usec()
		super._intercept_melee(team, origin, reach, direction, half_arc)
		totals.interception += Time.get_ticks_usec() - t

	func impact(record, victim, source: Vector2, expired_in_clear_space := false) -> void:
		var t := Time.get_ticks_usec()
		super.impact(record, victim, source, expired_in_clear_space)
		totals.hit += Time.get_ticks_usec() - t

	func prepare_grid() -> void:
		var t := Time.get_ticks_usec()
		super.prepare_grid()
		totals.grid += Time.get_ticks_usec() - t

	func _stage_flights(enabled: bool, visual_only: bool) -> void:
		var t := Time.get_ticks_usec()
		super._stage_flights(enabled, visual_only)
		totals.flight_staging += Time.get_ticks_usec() - t

	func _draw() -> void:
		var t := Time.get_ticks_usec()
		super._draw()
		totals.projectile_draw += Time.get_ticks_usec() - t

	func _process(delta: float) -> void:
		var t := Time.get_ticks_usec()
		super._process(delta)
		totals.projectile_idle += Time.get_ticks_usec() - t

func _make_projectile_system():
	if not section_probe: return super._make_projectile_system()
	var shots := MeteredShots.new()
	shots.totals = timing
	return shots

func _process(delta: float) -> void:
	if not section_probe:
		super._process(delta)
		return
	var blade: int = profile_totals.blade
	var propulsion: int = profile_totals.propulsion
	var environment: int = profile_totals.environment
	var t := Time.get_ticks_usec()
	super._process(delta)
	timing.idle += Time.get_ticks_usec() - t
	timing.idle_blade += profile_totals.blade - blade
	timing.idle_propulsion += profile_totals.propulsion - propulsion
	timing.idle_environment += profile_totals.environment - environment

func _submit_roster(delta: float) -> void:
	if not section_probe:
		super._submit_roster(delta)
		return
	var blade: int = profile_totals.blade
	var t := Time.get_ticks_usec()
	super._submit_roster(delta)
	timing.roster += Time.get_ticks_usec() - t - (profile_totals.blade - blade)

func _training_opponent() -> Dictionary:
	return super._training_opponent() if enemy_loadout.is_empty() else enemy_loadout.duplicate(true)

# Split paired opponents into staggered skirmishes on the training map.
# Only deployment and patrol orders change. No per-frame repositioning,
# target assignment, or override of the combat and steering controllers.
func _front_route(i: int) -> PackedVector2Array:
	var pair := i >> 1
	var section := pair % 12
	var rank := pair / 12
	var row := section / 3
	var column := section % 3
	# The middle rows pass between both HQs. Keep the flanks on their
	# own side and leave room for the outer rank to turn past the walls.
	var inside := row == 1 or row == 2
	var side := -1.0 if (i + column) % 2 == 0 else 1.0
	var phase := section * 2.4
	var x: float = (column - 1) * 1310.0 if inside else (column - 1) * 1580 + 88 * sin(phase)
	var center := midpoint + Vector2(x, (row - 1.5) * 655 + 51 * cos(phase))
	var axis := Vector2.from_angle((0.12 if inside else 0.23) * sin(phase + 1.1))
	var cross := axis.orthogonal()
	var depth := rank / 3
	var lane := (rank + section) % 3 - 1
	var flank := cross * (lane * 163 + 34 * (depth % 2) + 26 * sin(i * 1.8))
	var start := 308 + depth * 108 + 22 * sin(i * 2.3) if inside else 454 + depth * 133 + 53 * sin(i * 2.3)
	var stop := 155 + depth * 102 + 24 * cos(i * 0.9) if inside else 182 + depth * 150 + 67 * cos(i * 0.9)
	var origin := center + flank + axis * side * start
	var advance := center + flank + axis * side * stop
	var shift := cross * (90 * cos(phase + depth))
	return PackedVector2Array([origin, advance + shift, origin - shift, advance - shift])

# The training room starts with two seats, then this scene fills the roster.
func _setup_unit_batch(_roster_size: int) -> void:
	super._setup_unit_batch(population)

func _ready() -> void:
	super._ready()
	if fronts and "--field-wall" in OS.get_cmdline_user_args():
		# Away from the combat lanes, isolate the cost of a live map change.
		city.add_obstacle({"id":"flow_wall","x":500,"y":500,"width":90,"height":30,"owner":0})
		# Compare against the normal full-ray fallback, without adding any
		# external colliders (that would also invalidate movement sweeps).
		if "--full-rays" in OS.get_cmdline_user_args(): projectile_system.probe_terrain = false
		print("FRONTS field-wall terrain=", projectile_system.probe_terrain)
	var cols := ceili(sqrt(population * 16.0 / 9.0) / 2.0) * 2
	var rows := ceili(float(population) / cols)
	midpoint = Vector2(Session.city.width, Session.city.height) / 2
	var pitch := Vector2(86, 86)
	var extent := Vector2(cols, rows) * pitch + Vector2(620, 580) + Vector2.ONE * extra_margin * 2
	if fronts: extent = Vector2(5480,3080) + Vector2.ONE * extra_margin * 2
	var fit := get_viewport_rect().size / extent
	camera.zoom = Vector2.ONE * minf(fit.x, fit.y)
	camera.position = midpoint
	camera.reset_physics_interpolation()
	camera.force_update_scroll()
	ai_enabled = stage >= Stage.AI
	gauge = [100000000, 100000000]
	# Spawn at the final position. A thousand transient overlaps at the origin
	# would create half a million broad-phase pairs before the first step.
	for i in population:
		if fronts:
			anchors.append(_front_route(i)[0])
			continue
		var pair := (i % cols) >> 1
		var col := pair if i % 2 == 0 else cols - 1 - pair
		var cell := Vector2(col, floori(float(i) / cols))
		anchors.append(midpoint + (cell - Vector2(cols - 1, rows - 1) / 2) * pitch)
	for i in range(2, population):
		var unit: WarCombatActor
		if probe:
			var measured := preload("res://tests/thousand/probe_actor.gd").new()
			measured.meters = meters
			unit = measured
		else:
			unit = Actor.new()
		unit.actor_id = i
		unit.team = i % 2
		unit.spawn_index = i >> 1
		unit.position = anchors[i]
		unit.config = actors[unit.team].config.duplicate(true)
		add_child(unit)
		unit.fired.connect(_fire)
		unit.destroyed.connect(_destroyed)
		unit.feedback.connect(_feedback)
		actors.append(unit)
	var flags := OS.get_cmdline_user_args()
	var lanes := "--lanes" in flags
	for unit: WarCombatActor in actors:
		unit.visual.adaptive_poses = not "--classic-poses" in flags
		var i := unit.actor_id
		var p := anchors[i]
		unit.set_deployment_pending(false)
		unit.position = p
		unit.initial_position = p
		unit.path_refresh = (i % 10) * 0.11
		unit.facing = 0.0 if unit.team == 0 else PI
		if fronts:
			var route := _front_route(i)
			unit.facing = p.angle_to_point(route[1])
			if ai_enabled and not unit.is_player:
				ai.issue_order(i, "arena", {"kind":"patrol", "waypoints":Array(route.slice(1))})
		unit.visual.rotation = unit.facing
		unit.order_aim = Vector2.RIGHT.rotated(unit.facing)
		unit.order_target = p + unit.order_aim * 1200.0
		unit.order_move = unit.order_aim if stage >= Stage.POSE else Vector2.ZERO
		# Parallel lanes make exact traces independent of engine contact ordering.
		if lanes and stage in [Stage.MOTION, Stage.FIRE]: unit.order_move = Vector2.DOWN
		unit.order_fire = stage == Stage.FIRE
		unit.entry_remaining = 0.0
		unit.invulnerable = 0.0
		# Keep the whole roster alive while retaining hits, damage, stagger and cooldowns.
		unit.hp = 10000000.0
		unit.visual.moving = stage == Stage.POSE
		unit.visual.clock = float(i % 53) / 60.0
		unit.visual.update_pose(0.0)
		unit.reset_physics_interpolation()
		if stage <= Stage.RIG:
			unit.presentation_active = false
			unit.visible = stage == Stage.RIG
			unit.set_process(false)
			unit.visual.set_process(false)
		if stage == Stage.FIRE:
			unit.arsenal.weapon_ready[unit.slot] = float(i % 17) / 60.0
	presented_count = population
	render_rect = Rect2(midpoint - get_viewport_rect().size / camera.zoom / 2, get_viewport_rect().size / camera.zoom)
	spatial.rebuild(actors)
	_refresh_motion = true
	economy.setup(Session.room, actors)

func _fire(unit, origin: Vector2, direction: Vector2, data: Dictionary) -> void:
	emissions += 1
	if projectiles.size() >= projectile_system.LIMIT and data.has("projectile"): blocked_by_cap += 1
	var start := Time.get_ticks_usec() if probe or section_probe else 0
	super._fire(unit, origin, direction, data)
	if probe: meters.fire += Time.get_ticks_usec() - start
	if section_probe: timing.emission += Time.get_ticks_usec() - start
	peak_rounds = maxi(peak_rounds,projectiles.size())

# A reference floor for drawing: two real unit previews, one persistent texture per team.
# This is not used for animated stages or for aiming.
func bake() -> bool:
	for team in 2:
		var image_view := SubViewport.new()
		image_view.world_2d = World2D.new()
		image_view.transparent_bg = true
		image_view.size = Vector2i(192, 192)
		image_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		image_view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(image_view)
		var source: WarCombatActor = actors[team]
		var model := preload("res://scripts/gm_visual.gd").new()
		model.model = source.model
		model.weapon_slot = source.slot
		model.position = Vector2(96, 96)
		model.rotation = source.facing
		image_view.add_child(model)
		model.update_pose(0.0)
		model.reset_physics_interpolation()
		for i in 3: await RenderingServer.frame_post_draw
		var image := image_view.get_texture().get_image()
		image_view.queue_free()
		if image == null or image.get_used_rect().get_area() < 2600: return false
		var batch := MultiMeshInstance2D.new()
		batch.texture = ImageTexture.create_from_image(image)
		batch.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var quad := QuadMesh.new()
		quad.size = Vector2(image.get_size())
		var mesh := MultiMesh.new()
		mesh.transform_format = MultiMesh.TRANSFORM_2D
		mesh.mesh = quad
		mesh.instance_count = population >> 1
		for j in mesh.instance_count:
			mesh.set_instance_transform_2d(j, Transform2D(0.0, anchors[j * 2 + team]))
		batch.multimesh = mesh
		add_child(batch)
		batches.append(batch)
	return true

# Capture tails separately. A volley can dominate a tick even if its cost
# spread across the whole recording is small. These are nested timings.
var tick_costs := PackedInt64Array()
var slowest: Dictionary
func _physics_process(delta: float) -> void:
	if not running: return
	var shots := emissions
	var ai_time: int = profile_totals.ai
	var actor_time: int = profile_totals.actors
	var flight_time: int = profile_totals.projectiles
	var hit_time: int = timing.hit
	var emit_time: int = timing.emission
	var start := Time.get_ticks_usec()
	if stage == Stage.POSE:
		for unit: WarCombatActor in actors:
			unit.visual.advance_animation(delta)
	elif stage >= Stage.MOTION:
		if stage == Stage.EQUAL_AI:
			# Restore the 100-unit decision cadence without changing production budgets.
			decision_limit = population
		super._physics_process(delta)
		camera.position = midpoint
		peak_rounds = maxi(peak_rounds, projectiles.size())
	steps += 1
	var duration := Time.get_ticks_usec() - start
	tick_usec += duration
	if section_probe:
		if stage >= Stage.MOTION: outside_usec += duration - physics_usec
		tick_costs.append(duration)
		if duration > slowest.get("total_us",0):
			slowest = {"tick":steps,"total_us":duration,"shots":emissions-shots,"rounds":projectiles.size(),
				"ai_us":profile_totals.ai-ai_time,"actors_us":profile_totals.actors-actor_time,
				"projectiles_us":profile_totals.projectiles-flight_time,"hit_us":timing.hit-hit_time,
				"fire_us":timing.emission-emit_time}
	if trace: _record_step()

# Trace only in diagnostic runs. Hash the simulation, never draw timing or LOD.
func _record_step() -> void:
	var movement := 0
	var weapons := 0
	var health_state := 0
	var rounds := 0
	for unit: WarCombatActor in actors:
		movement = hash([movement,unit.position,unit.velocity,unit.facing,unit.boost_heat,unit.boosting,unit.order_move,unit.order_aim])
		weapons = hash([weapons,unit.slot,unit.secondary_slot,unit.ammo,unit.arsenal.weapon_ready,unit.arsenal.reserves,unit.arsenal.reloads,unit.arsenal.heats,unit.arsenal.locked,unit.arsenal.combo,unit.burst_left])
		health_state = hash([health_state,unit.hp,unit.shield_hp,unit.dp,unit.stun_remaining,unit.broken_parts])
	for p in projectiles:
		rounds = hash([rounds,p.owner.actor_id,p.position,p.direction,p.age,p.remaining,p.life])
	trace.store_csv_line(PackedStringArray([steps, movement, weapons, health_state, rounds, emissions, ai_updates]))

# Checked outside timed intervals. Count centers inside the actual viewport, not
# the larger padded culling rectangle used by the combat simulation.
func census() -> Dictionary:
	var box := get_viewport_rect()
	var visible_count := 0
	var moved := 0
	var active := 0
	var canvas := get_canvas_transform()
	if stage == Stage.BAKED:
		for batch in batches:
			if not batch.is_visible_in_tree(): continue
			for i in batch.multimesh.instance_count:
				var p := batch.multimesh.get_instance_transform_2d(i).origin
				if box.has_point(batch.get_global_transform_with_canvas() * p): visible_count += 1
	else:
		for unit: WarCombatActor in actors:
			if unit.hp <= 0 or unit.awaiting_deployment or not unit.visual.is_visible_in_tree(): continue
			if unit.position.distance_squared_to(anchors[unit.actor_id]) > 0.01: moved += 1
			if unit.visual.last_submit_tick >= 0: active += 1
			if box.has_point(canvas * unit.global_position): visible_count += 1
	return {"visible":visible_count, "moved":moved, "animated":active}
