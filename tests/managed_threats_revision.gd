extends SceneTree
var failed := 0
var checks := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, context: String):
	checks += 1
	if ok: return
	if failed < 4: push_error(context)
	failed += 1

func run():
	var AI = load("res://scripts/components/battle_ai.gd")
	var Flights = load("res://scripts/components/projectile_system.gd")
	seed(908)
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("NEWCITY_01")
	session.room.team_size = 50
	session.room.enemies = 50
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	var ref_ai = AI.new()
	ref_ai.world = world
	ref_ai.threat_field = null
	var native = world.ai
	if native.threat_field == null:
		push_error("Build the threat field first")
		quit(1)
		return
	for actor in world.actors:
		actor.position = Vector2(3400+randi_range(-430,430),3500+randi_range(-400,400))
		actor.velocity = Vector2.from_angle(randf_range(-PI,PI))*195
	for i in 144:
		var p = Flights.Shot.new()
		p.position = world.actors[i%100].position
		p.destination = p.position
		p.direction = Vector2.from_angle(randf_range(-PI,PI))
		p.speed = 850.123 + i*6.5
		p.ground = i%7==0
		p.owner = world.actors[i%100]
		p.weapon = {"mortar":{"blastRadius":60+i}}
		p.life = 1.2 if i%4==0 else 0.554
		world.projectiles.append(p)
	for tick in 61:
		world.elapsed += 1.0/60
		if tick == 52: world.projectiles.clear()
		for i in world.projectiles.size():
			var p = world.projectiles[i]
			p.direction = p.direction.rotated(0.04)
			p.position += p.direction * p.speed / 60
			p.life -= 1.0/60
			if (tick+i)%29 == 0: p.owner = null
			if tick == 36:
				p.owner = world.actors[(i+37)%100]
				p.life = 0.42
				p.ground = not p.ground
		ref_ai.prepare()
		native.prepare()
		check(ref_ai.projectile_cells.size() == native.threat_cells, "grid size")
		for actor in world.actors:
			for probe in [true,false]:
				var a: Vector2 = AI.Threats.avoid_projectiles(ref_ai,actor,probe)
				var b: Vector2 = AI.Threats.avoid_projectiles(native,actor,probe)
				check(a == b,"tick %d actor %d original %s native %s"%[tick,actor.actor_id,a,b])
		if tick in [9,40] and "--timings" in OS.get_cmdline_user_args():
			for ai in [ref_ai,native,native,ref_ai]:
				var start := Time.get_ticks_usec()
				for n in 360:
					world.elapsed += 1.0/60
					ai.prepare()
					for j in 20: ai.avoid_projectiles(world.actors[(j+n*20)%100])
				print("THREATS ",tick," managed=",ai==native," us=",(Time.get_ticks_usec()-start)/360.0)
			ref_ai.next_threat_refresh = -INF
			native.next_threat_refresh = -INF
	print("THREAT parity checks=",checks," failures=",failed)
	ref_ai.free()
	world.queue_free()
	await process_frame
	quit(1 if failed else 0)
