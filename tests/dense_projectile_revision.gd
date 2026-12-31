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
	if query == null or not query.has_method("remember_shield"):
		push_error("Build the managed project first.")
		quit(1)
		return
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
	print("DENSE PROJECTILE ", checks, " checks, ", failures, " failures")
	world.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)
