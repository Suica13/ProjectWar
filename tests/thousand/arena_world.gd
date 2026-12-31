extends WarBattleWorld
## Only this scene can exceed the room cap. The actual tick remains WarBattleWorld's.
enum Stage { BAKED, RIG, POSE, MOTION, FIRE, AI, EQUAL_AI }

var population := 100
var stage := Stage.BAKED
var running := false
var trace: FileAccess
var midpoint := Vector2.ZERO
var steps := 0
var probe := false
var meters := {"motor":0, "weapons":0, "abilities":0, "animation_clock":0, "pose_submit":0, "plates":0, "fire":0}
var blocked_by_cap := 0
var emissions := 0
var ai_plans := 0
var peak_rounds := 0
var tick_usec := 0
var batches: Array[MultiMeshInstance2D] = []
var anchors := PackedVector2Array()

func _ready() -> void:
	super._ready()
	var cols := ceili(sqrt(population * 16.0 / 9.0) / 2.0) * 2
	var rows := ceili(float(population) / cols)
	midpoint = Vector2(Session.city.width, Session.city.height) / 2
	var pitch := Vector2(86, 86)
	var extent := Vector2(cols, rows) * pitch + Vector2(620, 580)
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
	projectile_system.local_contacts = not "--flush-all-hits" in flags
	for unit: WarCombatActor in actors:
		unit.visual.adaptive_poses = not "--classic-poses" in flags
		unit.motor.cruise_enabled = not "--full-motor" in flags
		var i := unit.actor_id
		var p := anchors[i]
		unit.set_deployment_pending(false)
		unit.position = p
		unit.initial_position = p
		unit.path_refresh = (i % 10) * 0.11
		unit.facing = 0.0 if unit.team == 0 else PI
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

func _think(unit) -> void:
	# Think() includes a per-personality cooldown. Count new decisions separately.
	var prior: float = ai.memory.get(unit.actor_id, {}).get("next_decision", 0.0)
	super._think(unit)
	if ai.memory.get(unit.actor_id, {}).get("next_decision", 0.0) > prior:
		ai_plans += 1

func _fire(unit, origin: Vector2, direction: Vector2, data: Dictionary) -> void:
	emissions += 1
	if projectiles.size() >= projectile_system.LIMIT and data.has("projectile"): blocked_by_cap += 1
	var start := Time.get_ticks_usec() if probe else 0
	super._fire(unit, origin, direction, data)
	if probe: meters.fire += Time.get_ticks_usec() - start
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

func _physics_process(delta: float) -> void:
	if not running: return
	var start := Time.get_ticks_usec()
	if stage == Stage.POSE:
		for unit: WarCombatActor in actors:
			unit.visual.advance_animation(delta)
	elif stage >= Stage.MOTION:
		if stage == Stage.EQUAL_AI:
			# Restore the 100-unit decision cadence without changing production budgets.
			ai_decision_budget += maxf(0.0, ceili(population / 4.0) - AI_PER_TICK) * 0.8
		super._physics_process(delta)
		camera.position = midpoint
		peak_rounds = maxi(peak_rounds, projectiles.size())
	steps += 1
	tick_usec += Time.get_ticks_usec() - start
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
