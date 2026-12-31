extends SceneTree
## Compare the managed decision snapshot with the live script implementation.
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
	base.native_grid = null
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
			check(base.nearby(actor.position,radius) == grid.nearby(actor.position,radius),"live roster")
			check(base.nearby_damage(actor.position,radius) == grid.nearby_damage(actor.position,radius),"wreck order")
			check(base.nearest_lock(actor,actor.position,radius,1200.0) == grid.nearest_lock(actor,actor.position,radius,1200.0),"missile lock")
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
