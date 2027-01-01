extends SceneTree
var errors := 0

func _initialize(): call_deferred("run")

func check(ok: bool, label: String):
	print("PASS " if ok else "FAIL ",label)
	if not ok: errors += 1

func run():
	await simulate(false)
	await simulate(true)
	print("AI STAGING failures=",errors)
	quit(errors)

func simulate(orbit: bool):
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("ORBITAL_FRONT_3BASE" if orbit else "DENSE_FOREST")
	session.room.team_size = 7
	session.room.enemies = 1
	var w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	w.suspended = false
	var bots = w.actors.filter(func(a): return not a.is_player and a.team == 0)
	var point = w.control_points[0 if orbit else 1]
	var center = Vector2(point.x,point.y)
	var base = session.city.bases[0]
	var home = Vector2(base.x,base.y)
	for a in w.actors:
		a.set_deployment_pending(true)
	for i in bots.size():
		var a = bots[i]
		a.configure(session.default_config("RGM_79"))
		a.entry_remaining = 0
		a.set_deployment_pending(false)
		a.position = center + Vector2((-510 if orbit else -595) - (i%2)*110,(i-2.5)*82)
	await physics_frame
	await physics_frame
	for i in 360: w._physics_process(1.0/60)
	var nearest := INF
	var inside := 0
	for bot in bots:
		if bot.position.distance_to(center) < point.radius: inside+=1
		for other in bots:
			if other != bot: nearest = minf(nearest,bot.position.distance_to(other.position))
	check(inside==6 and nearest>70,"six inside, closest spacing "+str(nearest)+" inside "+str(inside))
	for i in 300:w._physics_process(1.0/60)
	check(point.owner==0,"capture completed")
	if not orbit:
		check_approach(w,home,bots)
		check_reservations(w,bots)
		w.queue_free()
		await process_frame
		return
	for i in bots.size():
		var a = bots[i]
		a.position = home + Vector2(5600,100*i)
		a.hp = a.attributes.hp * 0.1
		a.invulnerable = 0
		a.velocity = Vector2.ZERO
	for i in 45:w._physics_process(1.0/60)
	check(bots.all(func(a):return a.emergency_return_destination==base.id and a.emergency_return_remaining>8.0),"far retreats start normal recall to nearest carrier")
	# During a safe long-distance channel an enemy walks into the rear arc.
	var runner=bots.back()
	var enemy=w.actors.back()
	enemy.set_deployment_pending(false)
	enemy.entry_remaining=0
	enemy.position=runner.position+Vector2.UP*420
	w.spatial.rebuild(w.actors)
	var state=w.ai._state(runner)
	state.target=null
	state.next_safety_check=0.0
	w.ai.think(runner)
	check(runner.emergency_return_remaining<0 and state.has("last_exposure"),"unselected pursuer interrupts recall")
	enemy.set_deployment_pending(true)
	w.spatial.rebuild(w.actors)
	var start:Vector2=runner.position
	runner.position=start+Vector2.LEFT*320
	check(not w.ai.Staging.return_if_safe(w.ai,runner,state,base,null),"leaving a firefight still needs quiet time")
	w.elapsed+=4.2
	runner.position=start
	check(not w.ai.Staging.return_if_safe(w.ai,runner,state,base,null),"waiting on last combat position is unsafe")
	runner.position=start+Vector2.LEFT*320
	check(w.ai.Staging.return_if_safe(w.ai,runner,state,base,null),"safe after retreat and quiet interval")
	w._physics_process(1.0/60)
	var hit = bots.back()
	check(hit.emergency_return_remaining>9.9,"new recall actually starts after disengaging")
	hit.take_damage(10, hit.position + Vector2.UP * 150, w.actors.back())
	check(w.ai._state(hit).get("last_exposure")==hit.position,"damage marks unsafe location even when attacker disappears")
	for i in 90:w._physics_process(1.0/60)
	check(hit.emergency_return_remaining<0 and not hit.order_move.is_zero_approx(),"damage interrupts recall and resumes navigation")
	hit.set_deployment_pending(true)
	bots.pop_back()
	for i in 900:w._physics_process(1.0/60)
	for bot in bots:
		if not bot.supplying: print("Outside supply ",bot.actor_id," pos ",bot.position," home ",home," hp ",bot.hp," recall ",bot.emergency_return_remaining," idle ",w.supply_idle.get(bot.actor_id))
	check(bots.all(func(a):return a.supplying and a.emergency_return_remaining<0),"recall lands inside supply zone and repairs")
	var near = bots.back()
	near.position = home + Vector2(1450,0)
	near.hp = near.attributes.hp * 0.1
	for i in 50:w._physics_process(1.0/60)
	check(near.emergency_return_remaining<0 and not near.order_move.is_zero_approx(),"local retreat uses movement")
	var a = bots[0]
	var b = bots[1]
	a.position = home + Vector2(1350,0)
	b.position = a.position + Vector2(100,0)
	w.spatial.rebuild(w.actors)
	var first = w.ai.Staging.avoid_neighbors(w.ai,a,Vector2.RIGHT,true)
	var second = w.ai.Staging.avoid_neighbors(w.ai,b,Vector2.LEFT,true)
	check(first.y*second.y<0 and first.x<0.9,"oncoming allies slow and steer apart")
	w.queue_free()
	await process_frame

func check_reservations(w,bots):
	var site := Vector2(3200,2800)
	var left := site + Vector2.LEFT*100
	var right := site + Vector2.RIGHT*100
	var choices := PackedVector2Array([left,right])
	var claims := PackedInt32Array()
	var points := PackedVector2Array()
	claims.resize(w.actors.size())
	points.resize(w.actors.size())
	for bot in bots:
		bot.position = site + Vector2.LEFT*400
		bot.hp = 10000
		bot.awaiting_deployment = false
	var grid = w.spatial.native_grid
	w.spatial.rebuild(w.actors,true)
	grid.seed_stations(claims,points)
	check(grid.choose_station(bots[0].state_kernel,1,site,150,94,choices)==left,"first inbound bot prefers nearest spot")
	check(grid.choose_station(bots[1].state_kernel,1,site,150,94,choices)==right,"later arrival respects new claim in same wave")
	grid.release_station(bots[0].actor_id)
	check(grid.choose_station(bots[2].state_kernel,1,site,150,94,choices)==left,"immediate cancellation frees the spot")
	w.spatial.finish_decisions()
	bots[0].position = left
	w.spatial.rebuild(w.actors,true)
	claims[bots[0].actor_id] = 1
	points[bots[0].actor_id] = right
	grid.seed_stations(claims,points)
	check(grid.choose_station(bots[1].state_kernel,1,site,150,94,choices)==left,"reservation overrides current location")
	grid.release_station(bots[0].actor_id)
	check(grid.choose_station(bots[1].state_kernel,1,site,150,94,choices)==right,"standing unit still blocks its physical spot")
	check(grid.choose_station(bots[1].state_kernel,1,site,150,94,PackedVector2Array())==site,"solid ring preserves center fallback")
	w.spatial.finish_decisions()

func check_approach(w,home,bots):
	for i in bots.size():
		var a = bots[i]
		a.position = home + Vector2(1450+i%2*110, (i-2.5)*100)
		a.hp=a.attributes.hp*0.10
		a.velocity=Vector2.ZERO
		a.path.clear()
		a.path_refresh=0
		w.ai.memory.erase(a.actor_id)
	var gap:=INF
	for i in 840:
		w._physics_process(1.0/60)
		for bot in bots:
			for other in bots:
				if other!=bot:gap=minf(gap,bot.position.distance_to(other.position))
	for bot in bots:
		if not bot.supplying: print("Outside supply ",bot.actor_id," pos ",bot.position," home ",home," hp ",bot.hp," recall ",bot.emergency_return_remaining," idle ",w.supply_idle.get(bot.actor_id))
	check(bots.all(func(a):return a.supplying) and gap>=60,"supply all six, min distance "+str(gap))
