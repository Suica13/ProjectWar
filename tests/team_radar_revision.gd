extends SceneTree
const Codec = preload("res://scripts/network/battle_codec.gd")
var failures := 0
var checks := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func enemies(cache) -> Array:
	return cache.snapshot.filter(func(marker): return marker.team == 1)

func run():
	var Combat = load("res://scripts/ai/combat.gd")
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 2
	session.room.enemies = 1
	session.room.player_team = 0
	var w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	var cache = root.get_node("MapCache")
	cache.set_process(false)
	var a = w.actors[0]
	var ally = w.actors[1]
	var b = w.actors[2]
	var base := Vector2(50000,50000)
	for unit in w.actors:
		unit.configure(session.default_config("RGM_79"))
		unit.set_deployment_pending(false)
		unit.shield_hp = 0
		unit.entry_remaining = 0
	a.position = base-Vector2(5000,0)
	ally.position = base
	b.position = base+Vector2(700,0)
	var wall := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = Vector2(40,260)
	wall.add_child(shape)
	wall.position = base+Vector2(250,0)
	w.add_child(wall)
	await physics_frame
	await physics_frame
	w.elapsed = 1
	cache.refresh()
	check(cache.snapshot.size() == 2 and enemies(cache).is_empty(),"solid wall hides enemy but keeps teammates")
	var shots = w.projectile_system
	var aim := base+Vector2(850,0)
	check(shots.scope_endpoint(ally,base,aim).distance_to(base+Vector2(230,0)) < 0.2,"scope clips to front of first wall")
	check(shots.scope_endpoint(ally,base,base) == base,"zero-length scope")
	wall.queue_free()
	await physics_frame
	await physics_frame
	w.elapsed = 2
	cache.refresh()
	var spotted = enemies(cache)
	check(spotted.size() == 1 and spotted[0].position == b.position,"teammate shares detection outside player range")
	check(shots.scope_endpoint(ally,base,aim).distance_to(base+Vector2(660,0)) < 0.2,"enemy hull clips line after destruction of wall")
	check(shots.scope_endpoint(ally,base,base+Vector2(160,0)) == base+Vector2(160,0),"never extend past cursor")
	var last: Vector2 = b.position
	b.position += Vector2(5000,0)
	w.elapsed = 3
	cache.refresh()
	var ghosts = enemies(cache)
	check(ghosts.size()==1 and ghosts[0].position == last and ghosts[0].expires == 6,"lost contact freezes last position")
	var packet = Codec.unpack(Codec.pack({"radar_contacts":w.radar.contacts}))
	check(packet.radar_contacts == w.radar.contacts,"contact snapshot survives network encoding")
	var host_radar = w.radar
	# A fresh match has a separate history, even with identical actor IDs.
	var fresh = load("res://scripts/components/team_radar.gd").new()
	check(fresh.markers(w).size() == 2,"no memory shared across matches")
	var reverse = w.player
	w.player = b
	check(w.radar.markers(w).filter(func(m): return m.team == 0).size() == 1,"other team cannot see the distant player")
	w.player = reverse
	w.radar = load("res://scripts/components/team_radar.gd").new()
	w.is_authority = false
	w.radar.receive(packet.radar_contacts,w.actors.size())
	b.position = base + Vector2(300,0)
	w.elapsed = 5.99
	cache.refresh()
	ghosts = enemies(cache)
	check(ghosts.size()==1 and ghosts[0].position == last,"replica uses host memory even with conflicting local coordinates")
	cache.age = 0
	w.elapsed = 6.0
	cache._process(0.01)
	check(enemies(cache).is_empty(),"expires exactly after three simulation seconds")
	w.is_authority = true
	w.radar = host_radar
	cache.refresh()
	check(enemies(cache).size() == 1 and enemies(cache)[0].expires == 0,"reacquired")
	b.hp = 0
	w.elapsed = 7
	cache.refresh()
	check(enemies(cache).is_empty(),"dead enemy clears immediately")
	b.hp = 1
	ally.parked_by = 0
	w.elapsed = 8
	cache.refresh()
	check(enemies(cache).is_empty(),"abandoned hull cannot scout")
	ally.parked_by = -1
	ally.set_deployment_pending(true)
	w.elapsed = 9
	cache.refresh()
	check(enemies(cache).is_empty(),"undeployed allies cannot reveal enemies")
	check(is_equal_approx((Combat.ORDINARY_AIM_ERROR_DEGREES-Combat.SNIPER_AIM_ERROR_DEGREES)/(Combat.ORDINARY_AIM_ERROR_DEGREES-0.35),0.75),"sniper accuracy bonus reduced by one quarter")
	check(is_equal_approx((Combat.SNIPER_LEAD-0.65)/0.25,0.75),"sniper lead bonus reduced by one quarter")
	w.queue_free()
	await process_frame
	print("TEAM RADAR ",checks," checks, ",failures," failures")
	quit(int(failures>0))
