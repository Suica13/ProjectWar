extends SceneTree
## Compare a fixed decision snapshot with live actor reads and scalar moves.
## Use the .NET build and --headless --fixed-fps 60.
var failures := 0
var checks := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if ok: return
	if failures < 8: push_error(message)
	failures += 1

func _initialize() -> void: call_deferred("run")

func run() -> void:
	seed(11107)
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("NEWCITY_01")
	session.room.team_size = 18
	session.room.enemies = 18
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	var grid = world.spatial
	var base = load("res://scripts/spatial_index.gd").new()
	if grid.native_grid == null or world.motion_space == null:
		push_error("Build the managed simulation before this test")
		quit(1)
		return
	var steering = load("res://scripts/ai/staging.gd")
	var sensor = load("res://scripts/ai/perception.gd")
	var count: int = world.actors.size()
	for i in count:
		var unit = world.actors[i]
		unit.set_deployment_pending(false)
		world.ai.memory[i] = {"braking":false}
		world.ai.target_pressure[i] = i%4
	await physics_frame
	# Membership can change even when both output arrays keep their length.
	var first = world.actors[0]
	var second = world.actors[1]
	second.hp = 0
	second.exploded = true
	grid.rebuild(world.actors, true)
	check(first in grid.living and not second in grid.hittable, "initial membership")
	first.hp = 0
	first.exploded = true
	second.hp = 12000
	second.exploded = false
	grid.rebuild(world.actors, true)
	check(second in grid.living and not first in grid.hittable, "same-size membership change")
	# Cover boundaries, head-on traffic, tied enemies and an overlapping pair.
	for iteration in 60:
		for i in count:
			var unit = world.actors[i]
			unit.position = Vector2(2560,2560)+Vector2(randi_range(-225,225),randi_range(-225,225))
			unit.velocity = Vector2(randi_range(-225,225),randi_range(-225,225))
			if i%18<2: unit.position = Vector2(2560,2560)
			unit.awaiting_deployment = i%13==4
			unit.hp = 0 if i%11==3 else 12000+i*30
			unit.exploded = i%17==2
			world.ai.target_pressure[i] = (i+iteration)%4
		grid.rebuild(world.actors,true)
		base.rebuild(world.actors)
		check(grid.decisions != null,"decision snapshot missing")
		var queries := PackedInt32Array()
		var radii := PackedFloat64Array()
		for i in count:
			queries.append(i)
			radii.append(sensor.perception_radius(world.actors[i]))
		# The next two rosters share one threat refresh. Refreshes alternate
		# between caller-supplied pressure and versioned AI snapshots.
		if iteration % 3 == 0:
			grid.decisions.prepare_targets(queries,radii,world.ai.target_pressure,-1)
		else:
			if iteration % 3 == 2:
				for i in count: world.ai.target_pressure[i] = (i+iteration-1)%4
			grid.decisions.prepare_targets(queries,radii,world.ai.target_pressure,iteration-iteration%3)
		for team in 2:
			var point := Vector2(2560,2560)
			var radius: float = [0,80,225,450][iteration%4]
			var ally := false
			var enemy := false
			for other in base.nearby(point,radius):
				if other.awaiting_deployment: continue
				if other.team == team: ally = true
				elif other.parked_by < 0: enemy = true
			check(grid.decisions.ally_in_blast(point,radius,team)==ally,"blast safety against full nearby list")
			check(grid.decisions.recall_threat(world,point,team,radius,radius+1.0)==enemy,"recall safety against full nearby list")
		for i in count:
			var u = world.actors[i]
			var selected = grid.decisions.target_for(i,u.position,u.team,radii[i],world.ai.target_pressure,u,null)
			var expected = base.native_grid.choose_target(u.position,u.team,radii[i],world.ai.target_pressure,u,null)
			check(selected==expected,"ordered sensor result at %d/%d" % [iteration,i])
		for i in count:
			var actor = world.actors[i]
			var move := Vector2.from_angle(randf_range(-PI,PI)) if i%7 else Vector2.ZERO
			var staging := (i+iteration)%3 != 0
			var reference: Vector2
			var braking: bool
			var target
			for impl in [base,grid]:
				world.spatial = impl
				world.ai.memory[i].braking = false
				var actual: Vector2 = steering.avoid_neighbors(world.ai,actor,move,staging)
				var state := {"target":null,"rethink":0.0}
				var enemy = sensor.choose(world.ai,actor,state,1)
				if impl == base:
					reference = actual
					braking = world.ai.memory[i].braking
					target = enemy
				else:
					check(reference == actual,"steering at %d/%d: %s %s" % [iteration,i,reference,actual])
					check(braking == world.ai.memory[i].braking,"braking")
					check(target == enemy,"target pressure")
		grid.finish_decisions()
		for i in count:
			var actor = world.actors[i]
			actor.exploded = i%9 == 0
			actor.hp = 0 if i%5==0 else 1
			actor.position.x += 323 if i%2 else -321
			base.relocate(i)
			grid.relocate(i)
			var radius: float = [0,110,320,640,1800][i%5]
			# An independent scan guards against both grids making the same mistake.
			var visible: Array = grid.nearby(actor.position,radius)
			var damageable: Array = grid.nearby_damage(actor.position,radius)
			var expected_live := 0
			var expected_total := 0
			var lo: Vector2 = (actor.position - Vector2.ONE * radius) / grid.CELL_SIZE
			var hi: Vector2 = (actor.position + Vector2.ONE * radius) / grid.CELL_SIZE
			var size := hi.floor() - lo.floor() + Vector2.ONE
			var wide: bool = size.x * size.y > grid.living.size()
			var cells: PackedInt32Array = grid.native_grid.snapshot_cells()
			for peer in world.actors:
				if peer.exploded or actor.position.distance_squared_to(peer.position) > radius*radius: continue
				# A wreck absent at rebuild only returns to bucket queries once relocated.
				if not wide and cells[peer.actor_id] < 0: continue
				expected_total += 1
				if peer.hp > 0: expected_live += 1
			check(visible.size() == expected_live and damageable.size() == expected_total,"scan coverage")
			check(base.nearby(actor.position,radius) == visible,"live roster")
			check(base.nearby_damage(actor.position,radius) == damageable,"wreck order")
			check(base.nearest_lock(actor,actor.position,radius,1200.0) == grid.nearest_lock(actor,actor.position,radius,1200.0),"missile lock")
	# Fill more than one 64-row block and force reads during movement.
	# No real light, weapon, or motor nodes are needed for these extra rows.
	var roster: Array = world.actors.duplicate()
	var actor_script = load("res://scripts/combat_actor.gd")
	while roster.size() < 100:
		var unit = actor_script.new()
		unit.actor_id = roster.size()
		unit.team = unit.actor_id % 2
		roster.append(unit)
	for i in roster.size():
		var unit = roster[i]
		unit.position = Vector2(100+i*7,600)
		unit.hp = 100
		unit.exploded = i == 11
	grid.rebuild(roster)
	base.rebuild(roster)
	for i in roster.size():
		var unit = roster[i]
		unit.position = Vector2(1700,600)
		unit.exploded = i == 6
		grid.relocate(i)
		base.relocate(i)
		if i in [4,14,86]:
			check(grid.nearby_damage(unit.position,100)==base.nearby_damage(unit.position,100),"mid-step read %d"%i)
			check(grid.native_grid.snapshot_cells() == base.native_grid.snapshot_cells(), "cell snapshot %d"%i)
	check(grid.nearby(Vector2(1700,600),100)==base.nearby(Vector2(1700,600),100),"ordered movers")
	check(grid.native_grid.snapshot_cells() == base.native_grid.snapshot_cells(), "final cells")
	grid.rebuild(world.actors)
	for i in range(count,roster.size()): roster[i].free()
	var query = world.projectile_system.native_query
	var space = world.get_world_2d().direct_space_state
	var ray := PhysicsRayQueryParameters2D.new()
	ray.collision_mask = 1
	var clear := 0
	for i in 3000:
		ray.from = Vector2(randf_range(100,session.city.width-100),randf_range(100,session.city.height-100))
		ray.to = ray.from + Vector2.from_angle(i * 0.02) * randf_range(1,3000)
		if i%3 == 0: ray.to.y = ray.from.y
		if i%3 == 1: ray.to.x = ray.from.x
		if query.clear_corridor(ray.from,ray.to):
			clear += 1
			check(space.intersect_ray(ray).is_empty(),"incorrect sight rejection")
	check(clear>0,"empty corridors unused")
	world.add_child(StaticBody2D.new())
	check(not world.projectile_system.probe_sight,"custom colliders must disable static sight")
	print("CROWD PARITY checks=",checks," clear=",clear," failures=",failures)
	world.queue_free()
	await process_frame
	quit(1 if failures else 0)
