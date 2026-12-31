extends SceneTree
## Check exhaust geometry and particle lifetime parity in a real renderer.
var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok:bool, msg:String) -> void:
	checks += 1
	if ok: return
	if failures < 6: push_error(msg)
	failures += 1

func run() -> void:
	seed(14142)
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("NEWCITY_01")
	session.room.team_size = 50
	session.room.enemies = 50
	session.settings.particles = true
	var w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	w.set_process(false)
	var managed = w.propulsion_fx
	var original = load("res://scripts/components/propulsion_effects.gd").new()
	original.world = w
	w.add_child(original)
	original.streams = null
	managed.set_process(false)
	original.set_process(false)
	if managed.streams == null:
		push_error("Build the managed exhaust renderer first")
		quit(1)
		return
	var samples := 0
	for frame in 83:
		session.settings.particles = frame != 55
		w.elapsed += 0.034
		for unit in w.actors:
			var i: int = unit.actor_id
			unit.presentation_active = (i+frame)%13 != 0 and frame not in [4,5,23]
			unit.set_fog((i+frame)%11==0,0.0,true)
			unit.hp = 12000
			unit.boosting = true
			unit.visual.boosting = true
			unit.in_space = i%7 == 3
			unit.submerged = i%7 == 2
			unit.position = Vector2(3300+i%10*90+frame,2500+floori(i/10.0)*80)
			unit.visual.rotation = frame*0.05+i
			unit.velocity = Vector2.from_angle(i+frame*0.081)*300
		for fx in [original,managed]:
			fx.step(0.034)
			fx.jet_tick = -1
			fx._process(0)
		check(managed.trails == original.trails,"trail expiry order")
		check(managed.trail_high_water == original.trail_high_water,"ring high water")
		for name in ["batch","jet_batch","pilot_jets","sfs_jets"]:
			var a:MultiMesh = managed.get(name)
			var b:MultiMesh = original.get(name)
			check(a.visible_instance_count == b.visible_instance_count,"visibility "+name)
			if DisplayServer.get_name() == "headless": continue
			for j in a.visible_instance_count:
				samples += 1
				var at := a.get_instance_transform_2d(j)
				var bt := b.get_instance_transform_2d(j)
				check(at.is_equal_approx(bt),"matrix %s %d / %s %s"%[name,j,at,bt])
				if name=="batch": check(a.get_instance_color(j).is_equal_approx(b.get_instance_color(j)),"tint")
				check(a.get_instance_custom_data(j).is_equal_approx(b.get_instance_custom_data(j)),"nozzle bend "+name)
	if DisplayServer.get_name() != "headless": check(samples>10000,"rendered exhaust samples")
	if "--timings" in OS.get_cmdline_user_args():
		for fx in [original,managed,managed,original]:
			var physics := 0
			var jets := 0
			for i in 600:
				w.elapsed += 0.034
				var start := Time.get_ticks_usec()
				fx.step(0.034)
				var step_end := Time.get_ticks_usec()
				fx.jet_tick = -1
				fx._process(0)
				physics += step_end-start
				jets += Time.get_ticks_usec()-step_end
			print("PLUME managed=",fx==managed," step_us=",physics/600.0," jets_us=",jets/600.0)
	print("EXHAUST checks=",checks," failures=",failures," instances=",samples)
	w.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)
