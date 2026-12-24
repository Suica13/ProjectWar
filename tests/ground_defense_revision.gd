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
	var a = w.actors[1]
	a.configure(session.default_config("RGM_79"))
	a.set_deployment_pending(false)
	a.entry_remaining = 0
	a.invulnerable = 0
	a.shield_hp = 0
	a.position = s.center+Vector2.UP*300
	a.velocity = Vector2.ZERO
	w.spatial.rebuild(w.actors)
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
	var points_before: float = w.stats_for(a).points
	w.city.damage_building(s.building.body,defense.weapon,w.player)
	check(s.building.hp==10000 and base.hp==before,"no friendly damage")
	w.city.damage_building(s.building.body,defense.weapon,a)
	check(s.building.hp<10000 and is_equal_approx(before-base.hp,10000-s.building.hp),"one to one damage transfer")
	w.city.damage_building(s.building.body,{"damageComponents":{"shell":500000}},a)
	w.city.damage_building(s.building.body,defense.weapon,a)
	check(s.building.hp==0 and not s.gun.is_visible_in_tree() and is_equal_approx(before-base.hp,10000),"no overkill transfer")
	check(w.hq_contributions[s.building.parent_hq][a.actor_id]==10000 and w.hq_contributions.size()==1,"only headquarters receives score contribution")
	check(w.stats_for(a).points - points_before == floori(10000.0/base.max_hp*100)*w.HQ_POINTS_PER_PERCENT,"same score as damage dealt directly to base")
	for i in 12: defense.tick(1.0/60)
	check(shots.size()==3 and defense.towers[1].building.hp==10000,"only damaged turret falls silent")
	w.city.apply_building_health(s.building.parent_hq,0)
	check(defense.towers[3].building.hp==0 and defense.towers[4].building.hp>0,"replicated headquarters loss removes its own turrets")
	print("CHECK ground defense ",failures," failures")
	quit(1 if failures else 0)
