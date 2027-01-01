extends SceneTree
var failures := 0
func _initialize():
	call_deferred("run")

func check(value: bool, label: String):
	if not value:
		print("FAIL ",label)
		failures+=1
	else: print("PASS ",label)

func run():
	var s = root.get_node("Session")
	s.save_path="user://test-colony.json"
	s.reset_formation()
	s.create_room()
	s.select_map("ORBITAL_FRONT_3BASE")
	check(s.room.capacity==18 and s.city.bases.size()==4 and s.city.points.size()==5,"M map with four carriers and five points")
	s.room.team_size=1
	s.room.enemies=1
	s.room.faction=false
	var w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	w.ai_enabled=false
	w.suspended=false
	await physics_frame
	await physics_frame
	var defense = w.carrier_defense
	check(defense.ships.size()==4 and w.actors.size()==2,"no duplicate units")
	var shots := [0,0]
	var frames := []
	var clock := [0]
	w.visual_effect.connect(func(_id,pos,_dir,extra):
		if extra.has("base_aa"):
			shots[extra.base_aa]+=1
			frames.append([clock[0],pos]))
	for idx in 4:
		frames.clear()
		var ship = defense.ships[idx]
		var team:int=ship.team
		shots[team]=0
		var sign_x := 1 if team==0 else -1
		var foe = w.actors[1-team]
		var ally = w.actors[team]
		for actor in w.actors:
			actor.set_deployment_pending(false)
			actor.entry_remaining=0
			actor.invulnerable=0
			actor.shield_hp=0
			actor.hp=200000
			actor.velocity=Vector2.ZERO
		ally.position=ship.center+Vector2(sign_x*1350,415)
		foe.position=ship.center+Vector2(0,960)
		for point in s.city.points:
			var point_pos:=Vector2(point.x,point.y)
			check(not w.city.grid.is_point_solid(w.city.cell_for(point_pos)) and not w.city.route(ally.position,point_pos).is_empty(),"route "+str(team)+" to "+point.name)
		check(ship.guns.size()==4,"four mounts")
		var base=s.city.bases[idx]
		w.spatial.rebuild(w.actors)
		var sprite=w.city.building_sprites[ship.key].sprite
		var hull_scale := Vector2.ONE * 2.6 * 2.0 * preload("res://scripts/maps/battlefield_scale.gd").FACTOR
		check(sprite.scale.is_equal_approx(hull_scale),"ship hull at 2x MS pixel scale with battlefield scaling")
		check(ship.guns.all(func(g): return g.gun.scale.is_equal_approx(hull_scale / 1.25)), "AA follows ship mount scale")
		check(w.city.buildings[ship.key].has("hulls"),"ship-shaped base collision")
		check(w.city.base_radius(base)>base.height*0.5+40.0,"supply zone clear of bow")
		w.is_authority=false
		for i in 60: defense.tick(1.0/60)
		check(shots[team]==0 and foe.hp==200000,"client never authors fire or damage")
		w.is_authority=true
		for i in 189:
			clock[0]=i
			defense.tick(1.0/60)
		var direct=ship.weapon.damageProfile.direct
		check(direct.components=={"shell":800} and direct.dp==25 and ship.weapon.damageComponents==direct.components,"800 shell, 25 DP")
		var cadence:=true
		for gun in ship.guns:
			var times:=frames.filter(func(f):return absf(gun.center.distance_to(f[1]) - Vector2(6, 2).length() * ship.mount_scale) < 0.01)
			cadence=cadence and times.size()==21
			for k in range(1,times.size()):
				cadence=cadence and times[k][0]-times[k-1][0]==9
		check(cadence and shots[team]==84,"independent 0.15s cadence over 21 shots per gun "+str(shots[team]))
		check(foe.hp<200000 and ally.hp==200000,"damage limited to enemy")
		check(not defense.rounds.is_empty() and defense.rounds.all(func(r):return r.ship.key==ship.key),"shots belong to the firing ship")
		var before:int=shots[team]
		foe.position=ship.center+Vector2(2000*sign_x,500)
		w.spatial.rebuild(w.actors)
		for i in 190: defense.tick(1.0/60)
		check(shots[team]==before,"range limit")
		var cover: Dictionary=w.city.buildings["rift-5" if team==0 else "rift-30"]
		var wall_center: Vector2=cover.wall.get_center()
		check(not defense.clear_path(ship,ship.center,wall_center),"solid cover blocks LOS")
		w.city.apply_building_health(ship.key,0.0)
		foe.position=ship.center+Vector2(sign_x*600,0)
		w.spatial.rebuild(w.actors)
		for i in 140: defense.tick(1.0/60)
		check(shots[team]==before and w.city.buildings[ship.key].hp==0,"cease fire on loss")
	print("CHECK carrier defense ",failures," failures")
	quit(failures)
