extends SceneTree
## Exercise the real local controller, wire-shot restore and combat warm-up.
var failed := false

func check(value: bool, problem: String) -> void:
	if not value:
		push_error(problem)
		failed = true

func _initialize():
	call_deferred("run")

func pool_checks(world) -> void:
	var flights = load("res://scripts/components/projectile_system.gd")
	var system = world.projectile_system
	system.warm_shots(100, 0)
	check(system.pool.is_empty(), "Warm-up ignored its time budget")
	system.warm_shots(100, Time.get_ticks_usec() + 500000)
	check(system.pool.size() == 160, "Unexpected warm-up budget")
	var projectile = system.pool.pop_back()
	var network := {"old": true}
	var tether := {"limit": 77}
	projectile.weapon = {"category":"vulcan"}
	projectile.network_spec = network
	projectile.network_key = 12
	projectile.target = world.actors[1]
	projectile.owner = world.actors[2]
	projectile.tether_flight = tether
	projectile.direct_building = world
	projectile.hit_actors[1] = true
	projectile.client_confirmed = true
	projectile.shield_hit = true
	system.recycle(projectile)
	check(projectile.weapon.is_empty() and projectile.network_spec.is_empty() and projectile.network_key == -1, "Recycled shot holds weapon data")
	check(network.has("old") and tether.get("limit") == 77, "Detached resources were mutated")
	var weapon := {"category":"machine_gun","id":"test","projectile":{}}
	var row := [0,"test",Vector2.ONE,Vector2.RIGHT,100.0,0.0,2.0,1.0,false,Vector2.ZERO,1.0]
	system.restore_row(row,world.player,weapon,null,false,{})
	check(system.active.size() == 1 and system.active.back() == projectile, "Restored shot did not reuse the slot")
	check(projectile.owner == world.player and projectile.target == null and not projectile.vulcan, "Stale owner, target or interception flags")
	check(not projectile.shield_hit and not projectile.client_confirmed and projectile.direct_building == null and projectile.hit_actors.is_empty() and projectile.tether_flight.is_empty(), "Reused shot inherited a hit")
	for i in flights.MAX_IDLE_SHOTS + 10: system.recycle(flights.Shot.new())
	check(system.pool.size() == flights.MAX_IDLE_SHOTS and system.active[0] == projectile, "Pool overflow touched active shots")

func interception_checks(world) -> void:
	var flights = load("res://scripts/components/projectile_system.gd")
	var system = world.projectile_system
	system.active.clear()
	# Exercise the same bucket with new objects. Two guns can meet the
	# same missile in one step but the second round must survive the kill.
	var capacity := 0
	for cycle in 3:
		var missile = flights.Shot.new()
		missile.weapon = {"category":"missile"}
		missile.owner = world.actors[1]
		missile.position = Vector2(100,100)
		missile.hp = 100
		missile.life = 2
		system.active.append(missile)
		for j in 2:
			var bullet = flights.Shot.new()
			bullet.owner = world.player
			bullet.position = missile.position
			bullet.weapon = {"category":"vulcan","damage":100}
			bullet.life = 1
			system.active.append(bullet)
		system._intercept(1.0/60.0)
		check(missile.life == 0 and system.active[1].life == 0 and system.active[2].life > 0, "Interception changed hit order")
		if cycle == 0: capacity = system.native_query.interception_capacity
		check(system.native_query.active_interception_cells == 0 and system.native_query.interception_candidates == 2, "Stale interception grid")
		check(capacity >= 3 and capacity == system.native_query.interception_capacity, "Interception pool was not reused")
		system.active.clear()

func lock_checks(world) -> void:
	var shooter = world.player
	var near = world.actors[1]
	var far = world.actors[2]
	shooter.configure(root.get_node("Session").default_config("MS_06K"))
	for actor in world.actors:
		actor.set_deployment_pending(false)
		actor.fog_hidden = false
	shooter.position = Vector2(4000,3000)
	near.position = shooter.position + Vector2(300,0)
	far.position = near.position + Vector2(0,38)
	world.spatial.rebuild(world.actors)
	var index: int = shooter.weapon_ids.find("ZN_MS_06K_BigGun")
	check(index >= 0 and shooter.team != near.team and near.team == far.team, "Missing test weapon or opponents")
	if index < 0: return
	shooter.slot = index
	shooter.order_target = near.position
	world.probes = 0
	shooter.arsenal._update_lock(index,0.1)
	check(shooter.arsenal.lock_targets[index] == near and world.probes == 1, "Clear nearest target should need one ray")
	world.blocked[near.position] = true
	shooter.arsenal._update_lock(index,0.1)
	check(shooter.arsenal.lock_targets[index] == far, "Occluded nearest target hid valid alternative")
	world.blocked[far.position] = true
	shooter.arsenal._update_lock(index,0.1)
	check(shooter.arsenal.lock_targets[index] == null and shooter.arsenal.lock_progress[index] == 0, "Occlusion left a stale lock")

	world.blocked.clear()
	near.hp = 0
	shooter.arsenal._update_lock(index,0.1)
	check(shooter.arsenal.lock_targets[index] == far, "Destroyed nearest actor should not retain lock")
	near.hp = 1
	near.fog_hidden = true
	shooter.arsenal._update_lock(index,0.1)
	check(shooter.arsenal.lock_targets[index] == far, "Player lock selected an unseen actor")
	near.fog_hidden = false
	far.awaiting_deployment = true
	near.position = shooter.order_target + Vector2(137.5, 0)
	shooter.order_zoom = 1.0
	world.spatial.rebuild(world.actors)
	shooter.arsenal._update_lock(index,0.1)
	check(shooter.arsenal.lock_targets[index] == near, "Aiming circle should include its outer edge")
	far.awaiting_deployment = false
	var rng := RandomNumberGenerator.new()
	rng.seed = 713
	var grid = world.spatial
	for step in 500:
		# Mix grid and full-roster scans, equal distances and cell crossings.
		var at := Vector2(3200,3200) + Vector2(rng.randf_range(-65,65),rng.randf_range(-65,65))
		var offset := Vector2(rng.randi_range(-150,150),rng.randi_range(-150,150))
		near.position = at - offset
		far.position = at + offset if step%2 else at + Vector2(90,20)
		if step%5 == 0:
			grid.rebuild(world.actors)
		else:
			grid.relocate(near.actor_id)
			grid.relocate(far.actor_id)
		var radius := 137.5 if step%3 else 900.0
		var reach := INF if step%4 else 850.0
		var candidates = grid.nearby(at, radius)
		var expected = null
		var best := INF
		for other in candidates:
			if other.team == shooter.team or other.awaiting_deployment: continue
			if shooter.position.distance_to(other.position) > reach: continue
			var distance := at.distance_squared_to(other.position)
			if distance < best:
				best = distance
				expected = other
		check(grid.nearest_lock(shooter, at, radius, reach) == expected, "Lock order changed at step %d" % step)

func run() -> void:
	var session = root.get_node("Session")
	session.save_path = "user://rts_pool_test.json"
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 2
	var world = load("res://tests/fixtures/rts_ray_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	pool_checks(world)
	interception_checks(world)
	lock_checks(world)
	world.queue_free()
	for _i in 3: await process_frame
	print("RTS POOL AND LOCK failed=",failed)
	quit(1 if failed else 0)
