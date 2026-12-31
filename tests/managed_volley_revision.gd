extends SceneTree
## A new broad phase may admit extra contacts. It must never reject a real
## hit or change the visit order, even across immediate shield transitions.
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if ok: return
	if failures < 8: push_error(message)
	failures += 1

func run() -> void:
	seed(51420)
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("NEWCITY_01")
	session.room.team_size = 50
	session.room.enemies = 50
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_process(false)
	world.set_physics_process(false)
	var system = world.projectile_system
	var query = system.native_query
	if query == null or not query.has_method("probe_volley"):
		push_error("Requires a managed build")
		quit(1)
		return
	for actor in world.actors:
		actor.set_deployment_pending(false)
		actor.position = Vector2(3000+randi_range(-420,420),2600+randi_range(-420,420))
		actor.shield_hp = 2000 if actor.actor_id % 3 == 0 else 0
		actor.hit_radius_squared = [196.0,1600.0,2304.0][actor.actor_id%3]
	await physics_frame
	world.spatial.rebuild(world.actors)
	system.prepare_grid()
	var walls := PackedByteArray()
	walls.resize(world.city.shot_cells.size())
	query.set_terrain(walls,world.city.grid.region.size.x,world.city.CELL)
	for shot in 5000:
		var origin := Vector2(3000+randi_range(-512,512),2600+randi_range(-512,512))
		var direction := Vector2.from_angle(randf_range(-PI,PI))
		var travel := randf_range(1,800 if shot%20 == 0 else 60)
		var end := origin+direction*travel
		var team := shot%2
		var expected := []
		for actor in world.spatial.nearby_damage((origin+end)*0.5,80.0+travel*0.5):
			if actor.team == team: continue
			var offset: Vector2 = origin-actor.position
			var b := offset.dot(direction)
			if actor.shield_hp>0 or b*b-offset.length_squared()+actor.hit_radius_squared >= -0.01:
				expected.append(actor)
		var status: int = query.probe_volley(origin,end,direction,travel,team)
		check((status == 1 and expected.is_empty()) or (status == 2 and not expected.is_empty() and expected == system.ray_candidates),"ordered corridor %d"%shot)
		var actual: int = query.probe_segment(origin,end,direction,travel,team)
		var filtered := []
		for actor in expected:
			var offset: Vector2 = origin - actor.position
			var b := offset.dot(direction)
			var squared := offset.length_squared()
			var gap: float = b * b - squared + actor.hit_radius_squared
			if actor.shield_hp > 0 or gap < 0 or (-b - sqrt(gap) <= travel + 0.0001 and (squared <= actor.hit_radius_squared or -b + sqrt(gap) >= -0.0001)):
				filtered.append(actor)
		check((actual == 1 and filtered.is_empty()) or (actual == 2 and not filtered.is_empty() and filtered == system.ray_candidates), "segment order %d" % shot)
		if shot%30 == 0:
			var unit = world.actors[shot%world.actors.size()]
			unit.shield_hp = 0 if unit.shield_hp>0 else 1000
			if shot % 60 == 0: query.invalidate_contact(unit.actor_id, unit)
			else: query.invalidate_volley()
	walls.fill(1)
	query.set_terrain(walls,world.city.grid.region.size.x,world.city.CELL)
	check(query.probe_volley(Vector2(1120,100),Vector2(1121,100),Vector2.RIGHT,1,0) == 0,"terrain requires the exact physics ray")
	query.finish()
	walls.fill(0)
	query.set_terrain(walls,world.city.grid.region.size.x,world.city.CELL)
	# The first two rows are friendly and the third is just outside hull range.
	# This tests real shot clocks and iteration, with no effects or RNG on hits.
	for actor in world.actors:
		var index: int = actor.actor_id
		actor.position = Vector2(2800+28*(index%25),2500+(index/25)*28)
		actor.shield_hp = 0
		actor.hit_radius_squared = 1600.0
	world.spatial.rebuild(world.actors)
	var shot_script = load("res://scripts/components/projectile_system.gd").Shot
	check(system.advance_clear and system.probe_terrain,"terrain and flight probes available")
	var repeat := 240 if "--timings" in OS.get_cmdline_user_args() else 10
	for n in [12,48,160]:
		var reference := []
		for managed in [false,true,true,false]:
			system.filter_volleys = managed
			system.active.clear()
			for k in n:
				var info = shot_script.from_record({"owner":world.actors[0],"position":Vector2(2800+k%12*26,2496),
					"weapon":{"type":"shell","projectile":{}},"age":0.0,"life":10.0,"direction":Vector2.RIGHT,
					"remaining":5000.0,"speed":90.0,"elevation":1.0,"initial_elevation":1.0})
				info.straight_flight = true
				system.active.append(info)
			var started := Time.get_ticks_usec()
			for t in repeat: system.step(1.0/60.0)
			var duration := (Time.get_ticks_usec()-started)/float(repeat)
			var result := []
			for p in system.active: result.append([p.position,p.age,p.life,p.remaining,p.trail_clock,p.elevation,p.shield_hit])
			if reference.is_empty(): reference = result
			check(result.size()==n and result==reference,"full projectile step %d"%n)
			if repeat>10: print("SALVO n=",n," managed=",managed," us=",duration)
	print("SALVO CHECKS ",checks," failures ",failures)
	world.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)
