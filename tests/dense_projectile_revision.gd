extends SceneTree
## Conservative ray rejection must survive changes of allegiance and shield
## pose, even when all the rays are fired inside one simulation step.
var failures := 0
var checks := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		push_error(label)
		failures += 1

func _initialize() -> void:
	call_deferred("run")

func _round(owner, location: Vector2, spec: Dictionary):
	var shot = load("res://scripts/components/projectile_system.gd").Shot.from_record({
		"owner":owner,"position":location,"weapon":{"type":"shell","projectile":spec},
		"age":0.0,"life":2.0,"direction":Vector2.RIGHT,"remaining":500.0,"speed":90.0,"elevation":1.0})
	shot.straight_flight = true
	return shot

func check_melee_index(world, system, center: Vector2) -> void:
	var friend = world.actors[0]
	var enemy = world.actors[1]
	friend.team = 0
	enemy.team = 1
	var missile := {"interceptedBy":["melee"]}
	var shell = _round(enemy, center, {})
	var vulcan_only = _round(enemy, center, {"interceptedBy":["vulcan"]})
	var far = _round(enemy, center + Vector2(101,0), missile)
	var ally = _round(friend, center, missile)
	var edge = _round(enemy, center + Vector2(100,0), missile)
	for p in [shell, vulcan_only, far, ally]: system._register_shot(p)
	system._stage_flights(true, false)
	system._register_shot(edge)
	check(system._melee_targets == [far, ally, edge], "only explicit melee targets enter the interception list")
	system._intercept_melee(0, center, 100.0)
	check(edge.remaining == 0 and ally.remaining == 500 and far.remaining == 500,
		"same-tick launch on the boundary, friendly and out-of-reach protection")
	check(shell.remaining == 500 and vulcan_only.remaining == 500, "gunfire and vulcan-only missiles pass through")
	system._retire_shot(4, edge)
	var reused = system.pool.pop_back()
	reused.weapon = {"type":"shell","projectile":{}}
	reused.remaining = 400.0
	system._register_shot(reused)
	check(not reused.melee_interceptable and not system._melee_targets.has(reused), "pool reuse clears membership")
	# A network snapshot can replace a projectile without changing the size.
	var replacement = _round(enemy, center, missile)
	system.active[2] = replacement
	system._intercept_melee(0, center, 100.0)
	check(replacement.remaining == 0 and reused.remaining == 400, "same-size replacement before flight bind")
	system._stage_flights(true, false)
	check(system._melee_targets == [replacement, ally], "new roster rebuilt in projectile order")
	system._stage_flights(false, false)
	check(system._melee_targets.is_empty(), "closing flight batch releases projectile references")
	system.active.clear()

	var grid = world.spatial.native_grid
	friend.tackle_remaining = 0.3
	enemy.tackle_remaining = 0.2
	friend.hp = 1000
	enemy.hp = 1000
	check(grid.next_tackler(0) == 0 and grid.next_tackler(1) == 1, "live tackle order")
	enemy.tackle_remaining = 0
	check(grid.next_tackler(1) == -1, "counter can cancel the next actor before contact")
	friend.hp = 0
	check(grid.next_tackler(0) == -1, "dead actor has no tackle contact")

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("TRAINING")
	session.room.team_size = 50
	session.room.enemies = 50
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_process(false)
	world.set_physics_process(false)
	var system = world.projectile_system
	var query = system.native_query
	check(query != null, "mandatory projectile query")
	var center := Vector2(3000,2600)
	for actor in world.actors:
		actor.set_deployment_pending(false)
		actor.position = center
		actor.team = 0
		actor.shield_hp = 0
		actor.hit_radius_squared = 100.0
	check(world.actors.size() >= 96,"dense roster")
	world.spatial.rebuild(world.actors)
	system.prepare_grid()
	var walls := PackedByteArray()
	walls.resize(world.city.shot_cells.size())
	query.set_terrain(walls,world.city.grid.region.size.x,world.city.CELL)
	var a := center + Vector2(30, 0)
	var b := a + Vector2(12, 0)
	for i in 3:
		check(query.probe_segment(a,b,Vector2.RIGHT,12,0) == 1,"friendly cell %d" % i)
	var device := Node2D.new()
	device.position = a + Vector2(0, 90)
	query.watch_devices([device], 36.0)
	check(query.probe_segment(a,b,Vector2.RIGHT,12,0) == 1, "remote device keeps straight flight batched")
	device.position = b + Vector2(0,36)
	check(query.probe_segment(a,b,Vector2.RIGHT,12,0) == 0, "device tangent uses exact resolver")
	check(query.probe_flight(a,b,12,0) == 0, "device also stops owner-bound probe")
	query.finish()
	system.prepare_grid()
	check(query.probe_segment(a,b,Vector2.RIGHT,12,0) == 1, "device registration ends with volley")
	device.free()
	var target = world.actors[0]
	target.team = 1
	target.shield_hp = 600
	query.invalidate_contact(0,target)
	check(query.probe_segment(a,b,Vector2.RIGHT,12,0) == 2,"newly hostile, unknown pose")
	var pose := Transform2D(0.0,center + Vector2(36, -4))
	query.remember_shield(0,target,pose.affine_inverse(),Vector2(2,5),4.0)
	check(query.probe_segment(a,b,Vector2.RIGHT,12,0) == 2,"aligned shield")
	var tangent := Vector2(0,5)
	check(query.probe_segment(a+tangent,b+tangent,Vector2.RIGHT,12,0) == 2,"tangent shield")
	var miss := Vector2(0,8)
	check(query.probe_segment(a+miss,b+miss,Vector2.RIGHT,12,0) == 1,"shield and hull miss")
	check(query.probe_segment(center,b,Vector2.RIGHT,42,0) == 2,"hull contact")
	query.invalidate_volley()
	check(query.probe_segment(a+miss,b+miss,Vector2.RIGHT,12,0) == 2,"unknown pose after reset")
	check(query.body_row < 0, "a shield always defers to the full resolver")
	var peer = world.actors[1]
	peer.team = 1
	target.shield_hp = 0.0
	query.invalidate_volley()
	check(query.probe_segment(center - Vector2(14,0), center, Vector2.RIGHT,14,0) == 2 and
		query.body_row == 0 and query.body_distance == 4.0 and system.ray_candidates[0] == target,
		"equal hull contacts keep the original visit order")
	peer.position = center - Vector2(2,0)
	query.invalidate_contact(1,peer)
	check(query.probe_segment(center - Vector2(14,0), center, Vector2.RIGHT,14,0) == 2 and
		query.body_row == 1 and query.body_distance == 2.0 and system.ray_candidates[1] == peer,
		"a closer hull wins even if encountered later")
	target.shield_hp = 600.0
	query.invalidate_contact(0,target)
	check(query.probe_segment(center - Vector2(14,0), center, Vector2.RIGHT,14,0) == 2 and
		query.body_row < 0, "a potential shield suppresses the cached hull result")
	query.finish()
	var w := {"id":"test_mg","visualFx":{"shot":"machine"},"projectile":{
		"texture":"res://assets/projectiles/MG_1.png","trail":{"width":4.0},"spreadAngle":0.0}}
	var old = system._shell_plan(w,"machine")
	check(is_same(old,system._shell_plan(w.duplicate(true),"machine")),"share identical rounds")
	w.projectile.trail.width = 7.0
	var changed = system._shell_plan(w,"machine")
	check(old.projectile.trail.width == 4.0 and changed.projectile.trail.width == 7.0,"independent tracer")
	w.projectile.spreadAngle = 3.0
	check(system._shell_plan(w,"machine").projectile.spreadAngle == 3.0,"new spread")
	w.visualFx.shot = "rotary"
	var rotary = system._shell_plan(w,"rotary")
	check(rotary.projectile.fxStyle == "rotary" and not rotary.projectile.has("trail") and w.projectile.has("trail"),"rotary art isolated")
	check_melee_index(world, system, center)
	print("DENSE PROJECTILE ", checks, " checks, ", failures, " failures")
	world.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)
