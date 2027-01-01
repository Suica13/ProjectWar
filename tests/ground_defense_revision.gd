extends SceneTree

var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, message: String):
	print("PASS " if ok else "FAIL ",message)
	if not ok: failures += 1

func run():
	create_timer(25).timeout.connect(func():quit(1))
	var session = root.get_node("Session")
	var rules = preload("res://scripts/core/map_rules.gd")
	var release_maps: Array = rules.catalog(false).map(func(m):return m.id)
	check("DENSE_FOREST" in release_maps and "NEWCITY_01" in release_maps, "released maps available")
	for key in ["PVP_FOREST_PASS","ODESSA_01"]:
		check(key not in release_maps and rules.team_capacity(key,false)==0,"release rejects "+key)
		check(rules.catalog(true).any(func(m):return m.id==key and "WIP" in rules.map_label(m)) and rules.team_capacity(key,true)>0,"editor allows "+key)
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	session.select_map("PVP_NY_1")
	var w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	w.suspended = true
	await physics_frame
	var defense = w.ground_defense
	check(defense.towers.size()==16, "four turrets per fortress")
	var s = defense.towers[0]
	var pad = s.building.mount
	var visible_center := Vector2(pad.texture.get_image().get_used_rect().get_center())+Vector2(0.5,0.5)
	var pad_center:Vector2 = pad.to_global(visible_center-pad.texture.get_size()/2+pad.offset)
	check(pad_center.is_equal_approx(s.gun.global_position),"turret pivot centered on visible pad")
	var a = w.actors[1]
	a.configure(session.default_config("RGM_79"))
	a.set_deployment_pending(false)
	a.entry_remaining = 0
	a.invulnerable = 0
	a.shield_hp = 0
	a.position = s.center+Vector2.UP*300
	a.velocity = Vector2.ZERO
	w.spatial.rebuild(w.actors)
	var nearby: Array = defense.candidates
	w.spatial.native_grid.turret_targets(nearby, s.center, 300.0, s.team)
	check(nearby.size() == 1 and nearby[0] == a, "scan includes target on boundary")
	a.invulnerable = 0.1
	w.spatial.native_grid.turret_targets(nearby, s.center, 300.0, s.team)
	check(nearby.is_empty(), "live protection excludes target between grid rebuilds")
	a.invulnerable = 0.0
	w.spatial.native_grid.turret_targets(nearby, s.center, 299.0, s.team)
	check(nearby.is_empty(), "scan excludes target outside range")
	for tower in defense.towers: tower.scan = 100
	s.scan = 0
	s.yaw = -PI/2
	var shots := []
	var tick := [0]
	w.visual_effect.connect(func(id,p,angle,data):
		if data.get("tower_shot",-1)==0: shots.append([tick[0],p,id]))
	var ray := PhysicsRayQueryParameters2D.create(a.position,s.center,1)
	var impact := root.world_2d.direct_space_state.intersect_ray(ray)
	check(impact.get("collider")==s.building.body,"incoming fire hits the corner turret before the bunker")
	var hp = a.hp
	for i in 25:
		tick[0] = i
		defense.tick(1.0/60)
	print("turret shots ",shots)
	var direct: Dictionary = defense.weapon.damageProfile.direct
	check(defense.weapon.damageComponents.shell==800 and direct.components.shell==800,"turret round deals 800 before resistance")
	check(direct.dp==25 and defense.weapon.nativePayload.DpDamage==25,"turret round deals 25 DP")
	check(shots.size()==3 and shots[1][0]-shots[0][0]==9 and shots[2][0]-shots[1][0]==9,"0.15s between shots")
	if shots.size()>=3:
		check(shots[0][1].is_equal_approx(s.gun.to_global(Vector2(-4,-21.5))) and shots[1][1].is_equal_approx(s.gun.to_global(Vector2(4,-21.5))) and shots[2][1]==shots[0][1],"muzzles alternate at sprite tips")
	check(a.hp<hp,"round reaches enemy")
	var base = w.city.buildings[s.building.parent_hq]
	var before = base.hp
	var strength_before: Array = w.gauge.duplicate()
	var points_before: float = w.stats_for(a).points
	w.city.damage_building(s.building.body,defense.weapon,w.player)
	check(s.building.hp==80000 and base.hp==before,"no friendly damage")
	w.city.damage_building(s.building.body,defense.weapon,a)
	check(s.building.hp<80000 and base.hp==before and w.stats_for(a).points==points_before,"mount hit does not damage HQ or award HQ points")
	w.city.damage_building(s.building.body,{"damageComponents":{"shell":500000}},a)
	w.city.damage_building(s.building.body,defense.weapon,a)
	check(s.building.hp==0 and not s.gun.is_visible_in_tree() and base.hp==before,"80k mount destroyed while 50k HQ remains intact")
	check(w.hq_contributions.is_empty() and w.gauge==strength_before,"no HQ contribution or strength loss")
	check(w.stats_for(a).points - points_before == 600,"one mount bounty despite overkill")
	for i in 12: defense.tick(1.0/60)
	check(shots.size()==3 and defense.towers[1].building.hp==80000,"only damaged turret falls silent")
	var nav_before: PackedInt32Array = w.city.navigation_occupancy.duplicate()
	var eng = w.engineering
	var builder = w.player
	builder.configure(session.default_config("RGM_79T"))
	builder.set_deployment_pending(false)
	builder.entry_remaining = 0
	builder.switch_weapon(2)
	builder.arsenal.switch_remaining = 0
	builder.arsenal.weapon_ready[2] = 0
	builder.position = s.center + Vector2.UP * 130
	builder.order_target = s.center
	builder.facing = PI / 2
	w.spatial.rebuild(w.actors)
	await physics_frame
	eng.update_tower_ghosts()
	check(not s.building.lamps.visible and pad.visible and pad.modulate.a < 0.5 and s.building.body.collision_layer == 0, "friendly ghost only, no collision")
	check(eng.target_at(a,s.center).is_empty(), "enemy cannot repair dead mount")
	builder.switch_weapon(1)
	eng.update_tower_ghosts()
	check(not pad.visible, "ghost disappears when stowing wrench")
	builder.switch_weapon(2)
	builder.arsenal.switch_remaining = 0
	builder.arsenal.weapon_ready[2] = 0
	eng.update_tower_ghosts()
	var resources = builder.ammo[builder.slot]
	builder.order_fire = true
	eng.step_actor(builder,0.40)
	await physics_frame
	check(s.building.hp == 1000 and builder.ammo[builder.slot] == resources and s.building.get("repaired",false), "wrench raises destroyed mount")
	check(s.building.lamps.visible and pad.visible and pad.modulate.a == 1 and s.building.body.collision_layer == 1 and s.building.body.get_rid() in w.city.friendly_base_exclusions[builder.team], "restored art and collision")
	var mount_id: String = s.building.body.get_meta("building_id")
	w.city.damage_building(s.building.body,{"damageComponents":{"shell":500000}},a)
	check(w.stats_for(a).points-points_before==600,"partially rebuilt tower cannot award full bounty repeatedly")
	check(w.city.navigation_occupancy==nav_before, "no navigation leaks on second loss")
	w.city.apply_building_health(mount_id,80000)
	var nav_live: PackedInt32Array = w.city.navigation_occupancy.duplicate()
	w.city.apply_building_health(mount_id,80000)
	check(w.city.navigation_occupancy==nav_live and nav_before!=nav_live and w.city.walls[s.building.index]==s.building.wall,"replicated repair restores footprint exactly once")
	builder.position = s.center+Vector2.LEFT*200
	s.scan=0
	s.wait=0
	w.spatial.rebuild(w.actors)
	await physics_frame
	for i in 8: defense.tick(1.0/60)
	check(shots.size()>3,"repaired turret resumes firing")
	for hq in session.city.bases:
		for suffix in ["-wall-top","-wall-bottom"]:
			var wall: Dictionary = w.city.buildings["hq-"+str(hq.id)+suffix]
			check(wall.max_hp == 60000,"front wall HP")
			for shooter in [builder,a]:
				var prior:float = wall.hp
				w.city.damage_building(wall.body,defense.weapon,shooter)
				check(wall.hp < prior,"both sides damage front wall")
			check(wall.wall.size.y > wall.wall.size.x and (wall.body.position.x-hq.x)*(1-2*hq.owner)>0 and wall.owner==hq.owner,"vertical front wall")
	w.city.apply_building_health(s.building.parent_hq,0)
	eng.update_tower_ghosts()
	w.city.apply_building_health(mount_id,1000)
	check(not pad.visible and s.building.hp==0 and eng.target_at(builder,s.center).is_empty(),"no repair after HQ loss")
	check(defense.towers[3].building.hp==0 and defense.towers[4].building.hp>0,"replicated headquarters loss removes its own turrets")
	var plans = preload("res://scripts/maps/field_structures.gd")
	for kind in plans.TOWERS:
		check(plans.hp(kind)==(80000 if kind=="tower" else 40000),"turret HP "+kind)
	for kind in ["wall1h","wall1v","wall2h","wall2v"]:
		check(plans.hp(kind)==60000,"wall HP "+kind)
	# Use the open centre of the destroyed HQ for deterministic physics checks.
	var origin:Vector2 = base.wall.get_center()
	eng.spawn_site("900011111","radar",builder.team,origin)
	eng.spawn_site("900011112","wall1h",builder.team,origin+Vector2.DOWN*100)
	var radar:Dictionary=eng.sites["900011111"]
	var barrier:Dictionary=eng.sites["900011112"]
	for site in [radar,barrier]:
		site.hp=site.max_hp
		eng.commission(site)
	await physics_frame
	for x in [0,22,-22]:
		var line := PhysicsRayQueryParameters2D.create(origin+Vector2(x,-60),origin+Vector2(x,60),1)
		var collider = root.world_2d.direct_space_state.intersect_ray(line).get("collider")
		check((collider==radar.body)==(x==0),"radar transparent side margins "+str(x))
	w.city.damage_building(radar.body,defense.weapon,builder)
	check(radar.hp==radar.max_hp,"radar remains protected")
	for shooter in [builder,a]:
		var prior:float=barrier.hp
		w.city.damage_building(barrier.body,defense.weapon,shooter)
		check(barrier.hp<prior,"both sides damage built wall")
	builder.position=origin+Vector2.DOWN*170
	var before_swing:float=barrier.hp
	w.projectile_system.melee(builder,Vector2.UP,{"id":"test","type":"melee","damageComponents":{"melee":250}})
	check(barrier.hp<before_swing,"friendly melee damages built wall")
	print("CHECK ground defense ",failures," failures")
	quit(1 if failures else 0)
