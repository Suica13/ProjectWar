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

# Brute-force oracle for the managed index. Only the per-shot footprint is
# frozen on refresh. A recycled shot inside an old footprint has new geometry.
var footprints := []
var occupied := {}
var refresh_at := -INF

func sample(world) -> void:
	if world.elapsed < refresh_at: return
	refresh_at = world.elapsed + 0.1
	footprints.clear()
	occupied.clear()
	for shot in world.projectiles:
		if shot.life <= 0: continue
		var start: Vector2 = shot.destination if shot.ground else shot.position
		var end := start
		var pad := 100.0
		if shot.ground: pad = float(shot.weapon.mortar.blastRadius) + 60
		else: end += shot.direction * shot.speed * minf(0.55,shot.life)
		var lo := Vector2i(((start.min(end) - Vector2.ONE * pad) / 320.0).floor())
		var hi := Vector2i(((start.max(end) + Vector2.ONE * pad) / 320.0).floor())
		footprints.append([shot,Rect2i(lo, hi - lo + Vector2i.ONE)])
		for x in range(lo.x,hi.x+1):
			for y in range(lo.y,hi.y+1): occupied[Vector2i(x,y)] = true

func expected(actor, probe: bool) -> Vector2:
	var cell := Vector2i((actor.position / 320.0).floor())
	var result := Vector2.ZERO
	for item in footprints:
		if not item[1].has_point(cell): continue
		var p = item[0]
		if p.life <= 0 or not is_instance_valid(p.owner) or p.owner.team == actor.team: continue
		if p.ground:
			var radial: Vector2 = actor.position - p.destination
			var radius := float(p.weapon.mortar.blastRadius) + 60
			if p.life >= 1.2 or radial.length_squared() >= radius * radius: continue
			if probe: return Vector2.ONE
			result += radial.normalized() * (1 - radial.length()/radius)
		else:
			var offset: Vector2 = actor.position - p.position
			var speed: Vector2 = p.direction * p.speed - actor.velocity
			var closest := clampf(offset.dot(speed)/maxf(1,speed.length_squared()),0,0.45)
			var miss := offset - speed * closest
			if miss.length_squared() > 8100: continue
			if probe: return Vector2.ONE
			var side: Vector2 = p.direction.orthogonal()
			if side.dot(offset) < 0: side = -side
			result += side * (1 - miss.length()/90) * (1 - closest)
	return result.limit_length()

func run():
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
	var native = world.ai
	if native.threat_field == null:
		push_error("Build the threat field first")
		quit(1)
		return
	native.memory[0] = {"target":world.actors[50]}
	native.memory[1] = {"target":world.actors[50]}
	native.memory[2] = {"target":null}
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
	# Include both ordinary retained flights and script-only dynamic rounds.
	# Recycle the *same* row ids in reverse order between field refreshes.
	var source = world.projectile_system.native_query
	var view = Flights.FlightView.new()
	view.native = source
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
		for i in world.projectiles.size():
			var p = world.projectiles[i]
			if i % 2 or p.ground or p.owner == null or p.life <= 0: continue
			p.flight_row = source.seed_flight(p.position,p.direction,p.speed,p.life,2000.0,
					p.owner.state_kernel,0.0,0.0,1.0,false,true,false,-1,1.0,0.0,Vector2.INF,0.0,false)
			p.view = view
		view.stale = true
		var before: int = native.threat_field.sampled_rows
		sample(world)
		native.prepare()
		if tick == 0: check(native.threat_field.sampled_rows > before,"packed flights reached the threat field")
		if tick == 1: check(native.threat_field.sampled_rows == before,"reassigned ids cannot alias prior flights")
		check(native.next_threat_refresh == refresh_at,"wrong refresh time")
		check(native.target_pressure == {50:2},"target pressure")
		check(occupied.size() == native.threat_cells, "grid size")
		check(footprints.size() == native.threat_slots.size(),"stale shot membership")
		for actor in world.actors:
			for probe in [true,false]:
				var a: Vector2 = expected(actor,probe)
				var b: Vector2 = native.Threats.avoid_projectiles(native,actor,probe) if probe else native.avoid_projectiles(actor)
				check(a == b,"tick %d actor %d original %s native %s"%[tick,actor.actor_id,a,b])
		if tick in [9,40] and "--timings" in OS.get_cmdline_user_args():
			var start := Time.get_ticks_usec()
			for n in 360:
				world.elapsed += 1.0/60
				native.prepare()
				for j in 20: native.avoid_projectiles(world.actors[(j+n*20)%100])
			print("THREATS ",tick," managed us=",(Time.get_ticks_usec()-start)/360.0)
			refresh_at = -INF
			native.next_threat_refresh = -INF
	print("THREAT parity checks=",checks," failures=",failed)
	world.queue_free()
	await process_frame
	quit(1 if failed else 0)
