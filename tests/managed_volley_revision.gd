extends SceneTree
## A new broad phase may admit extra contacts. It must never reject a real
## hit or change the visit order, even across immediate shield transitions.
var checks := 0
var failures := 0
var last_frame: PackedFloat64Array

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if ok: return
	if failures < 8: push_error(message)
	failures += 1

func trace(world, query, rows: PackedFloat64Array, visual_only := false, plain := false) -> PackedFloat64Array:
	var order := PackedInt32Array()
	for i in 4:
		var j := (3 - i) * 7
		order.append(query.seed_flight(Vector2(rows[j], rows[j+1]), Vector2(rows[j+2], rows[j+3]),
			rows[j+4], rows[j+5], rows[j+6], world.actors[0].state_kernel, 0.25, 0.125, 1.0, false, plain, false, -1, 1.0, 0.0,Vector2.INF,0.0,false))
	query.order_flights(order)
	var barrier: int = query.advance_flights(3, 0.125, visual_only)
	var out := PackedFloat64Array([1.0 if barrier < 0 else float(barrier & 7)])
	var snapshot: PackedFloat64Array = query.flight_view()
	for slot in range(3, -1 if barrier < 0 else barrier >> 3, -1):
		out.append_array(snapshot.slice(slot * 7, slot * 7 + 4))
	last_frame = snapshot
	for slot in order: query.take_flight(slot)
	return out

func check_tracers(world, system, query) -> void:
	# A ground/smoke shot can be emitted between two native tracer runs.
	# The slot of a removed tracer can be reused without moving the other.
	var trails = system.trails
	trails.clear()
	var style: int = trails.style_index({"kind":"tracer","lifetime":1.0,"width":4})
	query.sample_trails(trails,Rect2(0,0,200,200))
	var seat = world.actors[0].state_kernel
	var first: int = query.seed_flight(Vector2(10,60),Vector2.RIGHT,100,1,120,seat,0,0,1,true,true,false,style,1.0,0.0,Vector2.INF,0.0,false)
	var last: int = query.seed_flight(Vector2(10,30),Vector2.RIGHT,100,1,120,seat,0,0,1,true,true,false,style,1.0,0.0,Vector2.INF,0.0,false)
	var outside: int = query.seed_flight(Vector2(10,240),Vector2.RIGHT,100,1,120,seat,0,0,1,true,true,false,style,1.0,0.0,Vector2.INF,0.0,false)
	query.order_flights(PackedInt32Array([first,-2,last,outside]))
	var initial: int = query.traced_segments
	check(query.advance_flights(3,0.05,true) == (1 << 3),"tracers stop at authored flight")
	trails.emit_indexed(Vector2(10,44),Vector2(15,44),style)
	check(query.advance_flights(0,0.05,true) == -1 and query.traced_segments == initial+2 and
			trails.size()==3 and trails.start_at(0)==Vector2(10,29) and trails.start_at(1)==Vector2(10,44) and
			trails.start_at(2)==Vector2(10,59),"tracer emission order and height across a manual trail")
	var sample: PackedFloat64Array = query.flight_view()
	check(sample[outside*7+5]==0.05 and sample[first*7+5]==0.0 and sample[last*7+5]==0.0,
		"offscreen trail credit remains unsampled")
	query.order_flights(PackedInt32Array([first,last,outside]))
	var orders: int = query.order_changes
	var deltas: int = query.incremental_orders
	query.take_flight(last)
	query.append_flights(1)
	var reused: int = query.seed_flight(Vector2(20,80),Vector2.RIGHT,100,1,120,seat,0,0,1,true,true,false,style,1.0,0.0,Vector2.INF,0.0,false)
	check(query.order_changes == orders and query.incremental_orders == deltas+1, "only additions transferred")
	check(reused == last and query.advance_flights(2,0.01,true)==-1 and trails.size()==3,
		"released slot reused without inheriting previous sample time")
	sample = query.flight_view()
	check(sample[first*7]==16 and sample[reused*7]==21,"reused slots keep distinct origins")
	for row in [first,outside,reused]: query.take_flight(row)
	# A cannon and a rocket use opposite sprite offsets. Gaps longer
	# than 100 ms (out of view, full trail buffer) must break the line.
	for offset in [5.0,-8.0]:
		trails.clear()
		var row: int = query.seed_flight(Vector2(30,60),Vector2.RIGHT,100,1,120,seat,
			0,0,4,true,true,false,style,4.0,0.0,Vector2(30,56),offset,true)
		query.order_flights(PackedInt32Array([row]))
		for dt in [0.03,0.02,0.02,0.12]:
			check(query.advance_flights(0,dt,true)==-1,"joined trail remains resident")
		check(trails.size()==3 and trails.start_at(0)==Vector2(30,56),"joined launch anchor")
		check(trails.start_at(1).is_equal_approx(Vector2(33+offset,56)),"joined trail retains previous tip")
		check(trails.start_at(2).is_equal_approx(Vector2(37+offset,56)),"break stale anchor")
		var final: PackedFloat64Array = query.take_flight(row)
		check(Vector2(final[7],final[8]).is_equal_approx(Vector2(49+offset,56)),"interception retains anchor")
	query.sample_trails(null,Rect2())
	trails.clear()

func check_shields(world, system, query) -> void:
	var attacker = world.actors[0]
	var target = world.actors[world.actors.size()-1]
	var old_position: Vector2 = target.position
	var origin := Vector2(500,700)
	var end := origin + Vector2(100,0)
	target.position = origin + Vector2(75,0)
	target.shield_hp = 900.0
	world.spatial.rebuild(world.actors)
	system.prepare_grid()
	# The public broad phase remains conservative; live flights resolve
	# the nearer of the two shapes directly, preserving tie order.
	for offset in [25,38,42]:
		query.invalidate_contact(target.actor_id,target)
		check(query.probe_segment(origin,end,Vector2.RIGHT,100,attacker.team)==2,
			"an unobserved shield is retained as a candidate")
		var inverse := Transform2D(0, origin+Vector2(offset,-3)).affine_inverse()
		query.remember_shield(target.actor_id,target,inverse,Vector2(3,6),3.0)
		var row: int = query.seed_flight(origin,Vector2.RIGHT,1000,1,120,attacker.state_kernel,
			0,0,1,true,true,false,-1,1,0,Vector2.INF,0.0,false)
		query.order_flights(PackedInt32Array([row]))
		var event: int = query.advance_flights(0,0.1,false)
		check(event==3 and query.event_victim==target and query.event_shield==(offset<=38)
			and is_equal_approx(query.body_distance,minf(35,offset-3)), "closest shield/hull %d"%offset)
		var result: PackedFloat64Array = query.take_impact(row)
		check(result.size() == 10 and Vector2(result[7],result[8]) == origin and result[9] == float(offset<=38)
			and Vector2(result[0],result[1]) == origin + Vector2.RIGHT * minf(35,offset-3),
			"committed shield/hull contact %d"%offset)
	target.shield_hp = 0
	query.invalidate_contact(target.actor_id,target)
	var after: int = query.seed_flight(origin,Vector2.RIGHT,1000,1,120,attacker.state_kernel,
		0,0,1,true,true,false,-1,1,0,Vector2.INF,0.0,false)
	query.order_flights(PackedInt32Array([after]))
	check(query.advance_flights(0,0.1,false)==3 and not query.event_shield and query.body_distance==35,
		"broken shield cannot stop the following round of the same volley")
	query.take_flight(after)
	target.position = old_position
	world.spatial.rebuild(world.actors)
	system.prepare_grid()

func check_barriers(world, system, query) -> void:
	# Interleave two safe flights, an immediate hull contact and a fourth
	# flight that the impact may invalidate. Compare with the general path.
	var clear := PackedFloat64Array([80,96,0,1,400,0.75,240])
	var hit := PackedFloat64Array([2800,2556,1,0,400,0.75,240])
	var rows := clear + clear + hit + clear
	var before: int = query.batched_segments
	var result: PackedFloat64Array = trace(world,query,rows)
	var moved := PackedFloat64Array([80,146,0.625,190])
	check(result == PackedFloat64Array([2]) + moved + moved and query.batched_segments == before + 2,
		"stop exactly before the first candidate")
	var staged: Array = system.ray_candidates.duplicate()
	check(query.probe_segment(Vector2(2800,2556),Vector2(2850,2556),Vector2.RIGHT,50,0) == 2 and
		not staged.is_empty() and staged == system.ray_candidates,"batch preserves ordered hull contacts")
	var expected = staged[query.body_row] if query.body_row >= 0 and query.body_row < staged.size() else null
	check(trace(world,query,rows,false,true) == PackedFloat64Array([3])+moved+moved and
		expected != null and query.event_victim == expected and query.event_origin == Vector2(2800,2556),
		"direct hull event respects the reference overlap and contact order")
	var expired := clear.duplicate()
	expired[6] = 30.0
	var stop := trace(world,query,expired+clear+clear+clear,false,true)
	var at_limit := last_frame
	check(stop == PackedFloat64Array([4]) and query.event_origin == Vector2(80,96) and
		at_limit.slice(21,27) == PackedFloat64Array([80,126,0.625,0,0.375,0.25]) and at_limit[15] == 96.0,
		"range event publishes the clipped endpoint before advancing any earlier shot")
	for column in [4,5,6]:
		rows[7+column] = {4:0.0,5:0.125,6:50.0}[column]
		check(trace(world,query,rows) == PackedFloat64Array([0])+moved,
			"stall, time or range boundary leaves unadvanced shot %d"%column)
		rows[7+column] = clear[column]
	check(result == PackedFloat64Array([2])+moved+moved, "batch output detached from subsequent scratch")
	check(trace(world,query,rows,true).size() == 17,"replicas ignore the host's contact grid")
	check_tracers(world,system,query)
	var shot_script = load("res://scripts/components/projectile_system.gd").Shot
	var reference := []
	for fast in [false,true]:
		system.active.clear()
		for k in 101:
			var p = shot_script.from_record({"owner":world.actors[k%2],"position":Vector2(250+k,180+k),
				"weapon":{"type":"shell","projectile":{}},"age":k/16.0,"life":10.0,
				"direction":Vector2.from_angle(k*0.131),"remaining":5000.0,"speed":145.113+k,
				"elevation":1.0,"initial_elevation":1.0})
			p.straight_flight = fast and k%17 != 0
			system.active.append(p)
		var reuse: int = query.reused_segments
		system.step(0.016)
		# The network can remove and reorder live shots between ticks. A
		# new direction, interception or speed correction invalidates one row.
		var restored = system.active.pop_at(3)
		system.active.insert(49, restored)
		system.active[7].speed = 667.25
		system.active[9].position = Vector2(312,240)
		system.active[10].direction = Vector2.LEFT
		system.active[44].remaining = 999
		system.active[59].life = 3.5
		system.step(0.025)
		var changes: int = query.order_changes
		var publications: int = query.flight_publications
		system.step(0.09)
		if fast:
			check(query.reused_segments >= reuse + 170, "unchanged flights only submit their previous slot")
			check(query.order_changes == changes and query.flight_publications == publications,
				"stable flight rows neither resubmit nor mirror on simulation-only steps")
		var state := []
		for p in system.active: state.append([p.position,p.age,p.life,p.remaining,p.trail_clock,p.shield_hit])
		if fast: check(query.flight_publications == publications + 1, "only one view for all consumers")
		if not fast: reference = state
		check(state.size()==101 and var_to_bytes(state)==var_to_bytes(reference),"mixed volley lifecycle and exact float order")
	system.active.clear()

func check_grazing(world, system, query, walls: PackedByteArray) -> void:
	# Deliberately mark empty floor as suspect. Only one shot in the
	# middle of the order visits it. Exact rays must leave clocks intact.
	var width: int = world.city.grid.region.size.x
	var cell: float = world.city.CELL
	var spot := Vector2(300,240)
	walls[int(spot.y/cell)*width+int(spot.x/cell)] = 1
	query.set_terrain(walls,width,cell)
	var shot = load("res://scripts/components/projectile_system.gd").Shot
	for x in [100,300,500]:
		var p = shot.from_record({"owner":world.actors[0],"position":Vector2(x,240),
			"weapon":{"type":"shell","projectile":{}},"life":10.0,"direction":Vector2.RIGHT,
			"remaining":500.0,"speed":50.0,"elevation":1.0,"initial_elevation":1.0})
		p.straight_flight = true
		system.active.append(p)
	var stops: int = query.wall_stops
	system.step(0.02)
	var changes: int = query.order_changes
	for step in 4:
		system.step(0.02)
		check(system.active.size() == 3 and system.active[1].position == spot + Vector2(step+2,0),
			"grazing shot advances once between two other rounds")
	check(query.wall_stops == stops + 5 and changes == query.order_changes, "exact miss keeps order")
	walls.fill(0)
	query.set_terrain(walls,width,cell)
	system.active.clear()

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
	check(query != null, "mandatory projectile query")
	var shield_checks := 0
	for actor in world.actors:
		var kernel = actor.arsenal.native_kernel
		if kernel.published_jobs: continue
		for layer in actor.visual.shield_layers:
			if layer.get("visibleWhen", {}).size() != 1 or layer.has("ammoWeapon"): continue
			var before: int = kernel.exposed_columns
			var visible: bool = actor.visual.layer_visible(layer)
			check(not kernel.published_jobs and kernel.exposed_columns == before, "shield read stays local")
			check(visible == actor.visual.layer_visible(layer, actor.visual.visibility_state(false)), "shield/full query parity")
			shield_checks += 1
	check(shield_checks > 0, "tested private shield queues")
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
		var nearby: Array = world.spatial.nearby_damage((origin+end)*0.5,80.0+travel*0.5)
		for actor in nearby:
			if actor.team == team: continue
			var offset: Vector2 = origin-actor.position
			var b := offset.dot(direction)
			if actor.shield_hp>0 or b*b-offset.length_squared()+actor.hit_radius_squared >= -0.01:
				expected.append(actor)
		var terrain: bool = query.probe(system.ray_candidates,origin,end,travel)
		check(not terrain and nearby == system.ray_candidates, "ordered corridor %d"%shot)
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
	check(query.probe_segment(Vector2(1120,100),Vector2(1121,100),Vector2.RIGHT,1,0) == 0,"terrain requires the exact physics ray")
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
	system.prepare_grid()
	check_shields(world,system,query)
	check_barriers(world,system,query)
	check_grazing(world,system,query,walls)
	var shot_script = load("res://scripts/components/projectile_system.gd").Shot
	check(system.probe_terrain,"terrain and flight probes available")
	var repeat := 240 if "--timings" in OS.get_cmdline_user_args() else 10
	for n in [1,7,12,48,160]:
		var reference := []
		# A general shot (guided/tether path) and an eligible straight
		# segment use the same C# query and must advance identical clocks.
		for straight in [false,true,true,false]:
			system.active.clear()
			for k in n:
				var info = shot_script.from_record({"owner":world.actors[0],"position":Vector2(2800+k%12*26,2496),
					"weapon":{"type":"shell","projectile":{}},"age":0.0,"life":10.0,"direction":Vector2.RIGHT,
					"remaining":5000.0,"speed":90.0,"elevation":1.0,"initial_elevation":1.0})
				info.straight_flight = straight
				system.active.append(info)
			var started := Time.get_ticks_usec()
			for t in repeat: system.step(1.0/60.0)
			var duration := (Time.get_ticks_usec()-started)/float(repeat)
			var result := []
			for p in system.active: result.append([p.position,p.age,p.life,p.remaining,p.trail_clock,p.elevation,p.shield_hit])
			if reference.is_empty(): reference = result
			check(result.size()==n and result==reference,"full projectile step %d"%n)
			if repeat>10: print("SALVO n=",n," straight=",straight," us=",duration)
	check(query.batched_segments > 100, "full volley exercises managed batched flight")
	print("SALVO CHECKS ",checks," failures ",failures)
	world.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)
