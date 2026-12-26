extends SceneTree
const Plans = preload("res://scripts/maps/field_structures.gd")
var failures := 0

func check(ok:bool, label:String):
	if not ok:
		failures += 1
		print("FAIL ",label)

func _initialize(): call_deferred("run")

func run():
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_physics_process(false)
	screen.set_process(false)
	var w = screen.world
	w.set_physics_process(false)
	w.suspended = false
	w.ai_enabled = false
	screen.deploying = false
	screen.deployment.hide()
	screen.intro_remaining = 0
	screen.touch_mode = false
	screen.training_panel.hide()
	screen.training_panel.switch_player(session.default_config("RGM_79T"))
	var a = w.player
	var eng = w.engineering
	var hud = screen.builder
	a.switch_weapon(2)
	a.arsenal.switch_remaining = 0
	a.arsenal.weapon_ready[2] = 0
	a.set_deployment_pending(false)
	a.entry_remaining = 0
	a.position = Vector2(2100,1500)
	a.facing = 0
	w.camera.position = a.position
	var other = w.actors[1]
	var center:Vector2 = a.position+Vector2(155,0)
	other.set_deployment_pending(false)
	other.entry_remaining = 0
	other.team = 1-a.team
	other.position = center+Vector2(200,0)
	other.velocity = Vector2.ZERO
	w.spatial.rebuild(w.actors)
	await physics_frame
	hud.refresh()
	check(not eng.place(a,"unknown",center),"invalid kind")
	var original:Array = [] if w.ground_defense==null else w.ground_defense.towers.duplicate()
	for tower in original: tower.scan = 100000
	var seen := {}
	for forbidden in ["tower","cn_a","ms_a","beacon","wall2h","orbit_mg_a"]:
		check(not eng.place(a,forbidden,center),"not a player blueprint "+forbidden)
	screen._update_instruments(0.01)
	check(screen.primary_card.ammo_label.text=="1000/1000","resource label")
	hud.open()
	hud.select_at(Vector2.UP)
	await process_frame
	if "--wheel-shot" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://Tester/EditorCheck/construction.png")
	var choices:Array = Plans.BLUEPRINTS
	for i in choices.size():
		var kind:String = choices[i]
		hud.wheel = true
		hud.select_at(Vector2.from_angle(PI+TAU*i/choices.size()))
		if i==0: await process_frame
		hud.select_item()
		check((hud.blueprint==kind or kind=="wall1h" and hud.blueprint=="wall1v") and not seen.has(kind),"unique wheel sector "+kind)
		seen[kind] = true
		hud.cancel()
		check(not w.transport.submit_command(a.actor_id,{"build_kind":kind+"_invalid","build_point":center}),"unknown plan "+kind)
		check(w.transport.submit_command(a.actor_id,{"build_kind":kind,"build_point":center}),"command "+kind)
		w.commands.clear()
		if kind=="depot":
			check(a.ammo[a.slot]==300,"four structures cost 700")
			a.arsenal.resupply(10)
		if not eng.place(a,kind,center):
			check(false,"placement "+kind)
			continue
		var site:Dictionary = eng.sites.values().back()
		check(site.wall.size==Plans.footprint(kind) and site.max_hp==Plans.hp(kind),"footprint and HP "+kind)
		var defense = w.ground_defense
		other.hp = 100000
		other.shield_hp = 0
		other.invulnerable = 0
		var turret := Plans.TOWERS.has(kind)
		if turret:
			defense.tick(0.1)
			check(defense.rounds.is_empty() and not site.lamps.visible,"unfinished "+kind)
		var initial:int=a.ammo[a.slot]
		var points:float=w.stats_for(a).points
		var count:int=5 if kind=="wall1h" else (40 if kind=="depot" else 10)
		if kind=="depot":
			check(site.max_hp==80000 and eng.nearest_depot(a).is_empty(),"unfinished depot unavailable")
			var zones := {}
			eng.add_supply_zones(zones)
			check(zones.is_empty(),"no premature supply")
		eng.stop(a)
		for n in range(count*33):
			if n==33:
				check(a.ammo[a.slot]==initial-20,"20 spent once "+kind)
				var snapshot = eng.snapshot()
				site.strokes = 0
				eng.restore(snapshot)
				check(site.strokes==1,"partial work synchronized "+kind)
			if n==(count-1)*33:check(not site.online and w.stats_for(a).points==points,"no early score "+kind)
			a.order_fire = true
			a.order_target = center
			eng.step_actor(a,1.0/60)
		check(a.ammo[a.slot]==initial-20*count and w.stats_for(a).points==points+20*count,"resources and score "+kind)
		check(site.online and site.hp==site.max_hp,"commission by wrench "+kind)
		if kind=="depot":
			var zones := {}
			eng.add_supply_zones(zones)
			check(eng.nearest_depot(a)!="" and eng.nearest_depot(other).is_empty(),"only friendly can use depot")
			check(zones.size()==1 and zones[a.team][0].center==center,"depot grants team supplies")
			check(a.ammo[a.slot]==200,"depot costs 800")
		if turret:
			var gun:Dictionary = defense.towers.back()
			check(site.lamps.visible and site.lamps.get_parent()==gun.gun,"live lamp follows mount "+kind)
			if kind!="tower":
				var profile:Array = Plans.TOWERS[kind]
				check(gun.weapon.damage==profile[3] and gun.weapon.damageProfile.direct.dp==profile[4] and gun.weapon.tuning.interval==profile[5],"balance "+kind)
			gun.yaw = 0
			gun.scan = 0
			defense.tick(0.01)
			if kind=="aa_a":
				check(defense.rounds.is_empty() and gun.target==null,"interceptor ignores actors")
			else: check(not defense.rounds.is_empty(),"loaded turret fires "+kind)
			if not defense.rounds.is_empty():
				var shot:Dictionary = defense.rounds.back()
				check(shot.ship==gun,"correct turret fires "+kind)
				check(shot.origin.is_equal_approx(gun.gun.to_global(Vector2(-gun.tip.y,-gun.tip.x))),"muzzle "+kind)
				if gun.weapon.category=="missile":
					check(shot.target==other,"guidance "+kind)
					for n in 3: defense.tick(0.201)
					check(gun.wait==5.0,"volley cooldown "+kind)
				else:
					for n in 25: defense.tick(0.01)
				check(other.hp<100000,"hit "+kind)
		if kind.begins_with("wall"):
			check(not defense.clear_path({"team":a.team},a.position,other.position),"wall blocks fire "+kind)
		if kind=="beacon": check(not eng.detects(a.team,other.position),"inert beacon")
		var state = eng.snapshot()
		eng.reset()
		defense.rounds.clear()
		eng.restore(state)
		var restored:Dictionary = eng.sites.values().back()
		check(w.stats_for(a).points==points+20*count,"no score on restore")
		check(restored.online and restored.kind==kind and restored.wall.size==site.wall.size,"restore "+kind)
		w.city.damage_building(restored.body,{"damageComponents":{"shell":100000.0}},other)
		eng._physics_process(0.01)
		check(eng.sites.is_empty(),"destroy site "+kind)
		check(defense.towers==original,"only original HQ mounts remain "+kind)
		await physics_frame
	check(not Plans.known("bm_a_green") and not Plans.known("mg_b") and not Plans.known("radar_b"),"removed plans")
	check(w.ground_defense.turret_weapon("ms_a").damage==2500 and w.ground_defense.turret_weapon("orbit_ms_a").explosionDamage==2500,"independent missile payloads")
	for pair in [["bm_a","bm_a_yellow"],["orbit_bm_pink","orbit_bm"]]:
		var pink = w.ground_defense.turret_weapon(pair[0])
		var yellow = w.ground_defense.turret_weapon(pair[1])
		check(pink.tower_tint!=yellow.tower_tint and pink.muzzleEffects!=yellow.muzzleEffects and pink.hitEffect!=yellow.hitEffect,"beam colors "+pair[0])
	check(seen.size()==5 and Plans.cost("wall1v")==100,"all entries reachable")
	check(a.ammo[a.slot]==200,"fifth structure costs 800")
	a.arsenal.resupply(2)
	check(a.ammo[a.slot]==400,"resource supply tick")
	a.arsenal.resupply(10)
	check(a.ammo[a.slot]==1000,"supply cap")
	a.ammo[a.slot]=19
	check(not eng.place(a,"mg_a",center),"less than one stroke cannot place blueprint")
	a.ammo[a.slot]=0
	a.arsenal.resupply(2)
	check(eng.place(a,"mg_a",center),"resources enable building again")
	var unfinished = eng.sites.values().back()
	a.ammo[a.slot]=0
	a.order_fire=true
	a.order_target=center
	eng.step_actor(a,0.4)
	check(unfinished.strokes==0 and a.ammo[a.slot]==0 and a.tool_motion<0,"empty tool cannot work")
	eng.reset()
	# Both players can finish a shared site on the same simulation tick.
	# The second contact sees a commissioned, fully repaired structure.
	other.configure(session.default_config("MS_06T"))
	other.team=a.team
	other.set_deployment_pending(false)
	other.entry_remaining=0
	other.switch_weapon(2)
	other.arsenal.switch_remaining=0
	other.arsenal.weapon_ready[2]=0
	other.facing=PI
	other.position=center+Vector2(155,0)
	w.spatial.rebuild(w.actors)
	a.ammo[a.slot]=100
	check(eng.place(a,"wall1v",center),"vertical wall")
	var wall=eng.sites.values().back()
	var total:float=w.stats_for(a).points+w.stats_for(other).points
	for n in 6:
		for builder in [a,other]:
			builder.order_fire=true
			builder.order_target=center
			eng.step_actor(builder,eng.STROKE)
	check(wall.online and wall.strokes==5 and a.ammo[2]==40 and other.ammo[2]==960,"cooperative cost")
	check(w.stats_for(a).points+w.stats_for(other).points==total+100,"cooperative completion only once")
	wall.hp -= 1500
	a.ammo[a.slot] = 0
	a.order_fire = true
	a.order_target = center
	eng.step_actor(a,eng.STROKE)
	check(a.ammo[a.slot]==0 and wall.hp==wall.max_hp-500,"free building repair with empty wrench")
	eng.reset()
	print("FIELD STRUCTURES ",seen.size()," kinds, ",failures," failures")
	quit(1 if failures else 0)
