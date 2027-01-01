extends SceneTree
var checks := 0
var failures := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func check_native_layers(v) -> void:
	if v.native_layers == null: return
	var before := checks
	var reference := Sprite2D.new()
	v.moving = true
	for slot in v.model.main_slots:
		v.weapon_slot = slot
		v.play_attack(str(v.model.weapons[slot].get("clip","Common_Shoot_A")))
		for i in 18:
			v.update_pose(1.0/60)
			for layer in v.active_transforms:
				var sprite: Sprite2D = layer.sprite
				layer.sprite = reference
				layer.last_x = INF
				layer.submit(v.battle_frame.values,v.clock,true)
				layer.sprite = sprite
				check(sprite.transform.is_equal_approx(reference.transform.scaled_local(sprite.scale)), "native transform " + str(sprite.name))
	reference.free()
	check(checks > before, "exercise visible layer transforms")

func check_segments(system, city, grid, query) -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 1818
	var bounds: Vector2 = Vector2(city.grid.region.size) * city.CELL
	var ray := PhysicsRayQueryParameters2D.new()
	ray.collision_mask = 1
	var space: PhysicsDirectSpaceState2D = city.get_world_2d().direct_space_state
	var rejected := 0
	var contacts := 0
	query.set_terrain(city.shot_cells, city.grid.region.size.x, city.CELL)
	for i in 3000:
		ray.from = Vector2(random.randf(), random.randf()) * bounds
		if i < city.walls.size():
			ray.from = city.walls[i].position - Vector2(40, -1)
			ray.to = ray.from + Vector2(80, 0)
		else:
			ray.to = ray.from + Vector2.from_angle(random.randf()*TAU) * random.randf_range(0.5, 530.0)
		var travel := ray.from.distance_to(ray.to)
		var test_wall: bool = query.probe(system.ray_candidates, ray.from, ray.to, travel)
		var hit := not space.intersect_ray(ray).is_empty()
		if not test_wall: rejected += 1
		if hit: contacts += 1
		check(not hit or test_wall, "wall false negative at " + str(ray.from))
		check(system.ray_candidates == grid.nearby_damage((ray.from+ray.to)/2, travel/2+80), "segment candidate order")
	print("Terrain probes=", 3000, " rejected=", rejected, " contacts=", contacts)
	check(contacts > 0 and rejected > 0, "both occupied and clear shots tested")

func check_flight(system, query, grid, city) -> void:
	# Isolate the flight shortcut from the real terrain probes above.
	var empty := PackedByteArray()
	empty.resize(city.shot_cells.size())
	query.set_terrain(empty, city.grid.region.size.x, city.CELL)
	var candidates: Array = system.ray_candidates
	var shot := {"life":1.0,"age":0.0,"position":Vector2(60,70),"direction":Vector2.RIGHT,
		"owner":grid.actors[0],"remaining":100.0,"speed":40.0,"trail_clock":0.0,
		"initial_elevation":5.0,"elevation":5.0,"descent_time":0.5,"shield_hit":true}
	var Shot = load("res://scripts/components/projectile_system.gd").Shot
	check(query.probe_flight(Vector2(60,70),Vector2(65,70),5.0,0)==1, "empty corridor")
	check(query.probe_flight(Vector2(340,320),Vector2(345,320),5.0,0)==2, "occupied corridor")
	var p = Shot.from_record(shot)
	check(system.advance_flight(p,0.125)==1, "unobstructed straight flight")
	check(p.position==Vector2(65,70) and p.remaining==95.0 and p.elevation==4.0, "flight position and descent")
	check(p.age==0.125 and p.life==0.875 and p.trail_clock==0.125 and not p.shield_hit, "flight clocks")
	for change in [{"life":0.125},{"remaining":5.0},{"speed":0.0},{"position":Vector2(340,320)}]:
		var original := shot.merged(change,true)
		p = Shot.from_record(original)
		var status: int = system.advance_flight(p,0.125)
		if change.has("position"):
			check(status==2 and candidates.size()>1, "contact returns candidates to the exact resolver")
		else:
			check(status==0, "expiry or stalled shot returns to the regular resolver")
		check(original.keys().all(func(k):return p.get(k)==original[k]), "a delegated shot must not advance twice")
	empty.fill(1)
	query.set_terrain(empty, city.grid.region.size.x, city.CELL)
	check(query.probe_flight(Vector2(60,70),Vector2(65,70),5.0,0)==0, "wall blocks open flight")
	check(query.probe_segment(Vector2(340,320),Vector2(345,320),Vector2.RIGHT,5.0,0)==0, "wall blocks occupied segment")
	p = Shot.from_record(shot)
	check(system.advance_flight(p,0.125)==0 and shot.keys().all(func(k):return p.get(k)==shot[k]), "possible wall always delegates")

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 8
	session.room.enemies = 7
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	var system = world.projectile_system
	var grid = world.spatial
	var query = system.native_query
	var trails = system.trails
	for i in 1600:
		trails.emit(Vector2(i,0),Vector2(i,10),{"lifetime":0.5 if i % 2 else 0.1})
	trails.step(0.25)
	check(trails.size()==800,"trail expiry")
	for i in 800:
		check(trails.start_at(i).x==i*2+1,"stable trail order")
		trails.emit(Vector2(2000+i,0),Vector2(2000+i,10),{})
	for i in 800:
		check(trails.start_at(i+800).x==2000+i,"trail slots stay unique")
	trails.clear()
	check(trails.is_empty(),"training reset clears trails")
	check(query != null, "mandatory projectile query")
	for i in world.actors.size():
		world.actors[i].position = Vector2(315+i*29, 318+(i%3)*41)
	grid.rebuild(world.actors)
	world.actors[3].position += Vector2(320, 0)
	grid.relocate(3)
	system.prepare_grid()
	var actual = system.ray_candidates
	for center in [Vector2.ZERO,Vector2(320,320),Vector2(639,375),Vector2(500,337)]:
		for radius in [25.0,80.0,240.0,1000.0]:
			query.nearby(actual,center,radius)
			check(actual == grid.nearby_damage(center,radius),"native candidate ordering")
	await physics_frame
	check(system.probe_terrain, "static map enables terrain rejection")
	check_segments(system, world.city, grid, query)
	check_flight(system, query, grid, world.city)
	var city = world.city
	query.set_terrain(city.shot_cells, city.grid.region.size.x, city.CELL)
	var vacant: int = city.shot_cells.find(0)
	var columns: int = city.grid.region.size.x
	var spot := Vector2(vacant % columns + 0.5, floori(float(vacant) / columns) + 0.5) * float(city.CELL)
	check(query.clear_corridor(spot, spot + Vector2.RIGHT), "construction site starts open")
	city.add_obstacle({"id":"test_wall", "x":spot.x, "y":spot.y, "width":90, "height":30, "owner":0})
	check(system.probe_terrain and not query.clear_corridor(spot, spot + Vector2.RIGHT), "live wall updates terrain without disabling volleys")
	for i in city.shot_cells.size():
		var center := Vector2(i % columns + 0.5, floori(float(i) / columns) + 0.5) * float(city.CELL)
		if query.clear_corridor(center, center) != (city.shot_cells[i] == 0):
			check(false, "live grid disagrees with map at cell %d" % i)
			break
	city.retire_obstacle("test_wall")
	check(system.probe_terrain, "removing wall preserves terrain rejection")
	var extra := StaticBody2D.new()
	world.add_child(extra)
	check(not system.probe_terrain, "external collider returns to full rays")
	query.finish()
	query.nearby(actual,Vector2(320,320),80.0)
	check(actual.is_empty(), "finished query releases the grid")
	var swapped = world.actors.duplicate()
	swapped.reverse()
	grid.rebuild(swapped)
	system.prepare_grid()
	query.nearby(actual,Vector2(320,320),240.0)
	check(actual == grid.nearby_damage(Vector2(320,320),240.0), "swapped roster rebinds before collision")
	query.finish()
	grid.rebuild(world.actors)
	system.prepare_grid()
	query.nearby(actual,Vector2(320,320),240.0)
	check(actual == grid.nearby_damage(Vector2(320,320),240.0), "original ordering restored")
	query.finish()
	var v = world.player.visual
	var rig = v.battle_rig
	var sampler = v._clip_sampler("OnMovingWalk")
	var live := "--live-motion" in OS.get_cmdline_user_args()
	if not live:
		check(not sampler.baked_channels.is_empty(),"walk track available")
		var before: int = rig.offline_frames
		var walk: Dictionary = v.pose_for("OnMovingWalk",0.316)
		var frame = v._baked(v.last_sample)
		check(rig.offline_frames > before,"skeleton frame from archive")
		check(frame.values == rig._evaluate(walk,frame.legacy).values,"packed values match evaluator")
		var edited: Dictionary = rig.skeleton.duplicate(true)
		edited.Body.x = float(edited.Body.get("x",0)) + 1
		var other = load("res://scripts/core/unit_rig.gd").compile_battle(edited)
		var reloaded = other.bake(walk,frame.legacy,v.last_sample.get_instance_id(),sampler.clip_key,v.last_sample.frame)
		check(other.offline_frames == 0 and reloaded.values == other._evaluate(walk,frame.legacy).values,"modified skeleton falls back to live solve")
		var modified: Dictionary = v.model.animations.OnMovingWalk.duplicate(true)
		modified.duration += 0.03125
		var custom = load("res://scripts/core/pose_sampler.gd").new(modified, -1)
		check(custom.baked_channels.is_empty() and custom.at_frame(3)==custom.sample(0.05),"modified clip avoids stale baked channels")
	check_native_layers(v)
	print("BATCH checks=",checks," native_query=",query!=null," native_layers=",v.native_layers!=null," failures=",failures)
	quit(1 if failures else 0)
