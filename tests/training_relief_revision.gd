extends SceneTree
var checks := 0
var failures := 0
func check(ok:bool,what:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(what)

func _initialize(): call_deferred("run")

func capture(label:String):
	if not "--height-capture" in OS.get_cmdline_user_args():return
	for i in 10:await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://Tester/height-"+label+".png")

func fire(w,shooter,target,aim:=Vector2.INF) -> bool:
	shooter.order_target=target.position if not aim.is_finite() else aim
	var weapon=shooter.model.weapons.filter(func(item):return item.has("projectile") and not item.get("type","")=="melee")[0].duplicate(true)
	weapon.projectile.spreadAngle=0
	weapon.projectile.speedVariation=0
	weapon.tuning.speed=1200
	weapon.tuning.range=1000
	target.shield_hp=0
	target.invulnerable=0
	w.spatial.rebuild(w.actors)
	var before=target.hp
	w.projectile_system.fire(shooter,shooter.position,shooter.position.direction_to(target.position),weapon)
	for i in 32:w.projectile_system.step(1.0/60)
	w.projectile_system.active.clear()
	return target.hp<before

func run():
	var session = root.get_node("Session")
	session.reset_formation()
	preload("res://scripts/training/training_session.gd").prepare()
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	var w=screen.world
	var panel=screen.training_panel
	screen.set_physics_process(false)
	w.set_physics_process(false)
	var grid = w.city.relief
	var a=w.player
	var b=w.actors[1]
	var env=a.UnitEnvironment
	for i in 6:
		panel.jump_to(i)
		check(grid.altitude(a)==[0,20,40,60,-10,-20][i],"station "+str(i))
	check(a.submerged and a.over_water,"deep water mode")
	check(w.projectile_system._surface_elevation(a.position)==-19,"deep projectile")
	a.position=Vector2(2400,2239)
	grid.after_move(a,Vector2(2400,2241))
	check(a.position.y==2239 and not a.cliff_fall,"walk from deep to shallow anywhere")
	panel.jump_to(4)
	check(a.over_water and a.submerged,"shallow underwater view")
	check(w.projectile_system._surface_elevation(a.position)==-9,"shallow projectile")
	b.position=Vector2(1160,1920)
	check(grid.sight(a,b) and grid.sight(b,a) and env.melee_contact(a,b),"shore line of sight")
	check(fire(w,a,b) and fire(w,b,a),"shore exchange")
	b.elevation=5
	check(grid.sight(a,b) and grid.sight(b,a),"boost clearance does not obstruct shallow shot")
	b.elevation=1
	panel.reset_units()
	for y in [2079,2081]:
		a.position=Vector2(1160,y)
		grid.after_move(a,Vector2(1160,4160-y))
		env.step(a,1.0/60)
		screen._update_view_filter()
		check(a.position.y==y and not a.cliff_fall and grid.altitude(a)>-10 and grid.altitude(a)<0,"smooth shore "+str(y))
		check(not a.submerged and not screen.water_filter_active,"dry before sinking or on exit")
		for tick in 60:env.step(a,1.0/60)
		screen._update_view_filter()
		check(grid.altitude(a)==(0 if y==2079 else -10),"cross shore "+str(y))
		check(screen.water_filter_active==(y==2081) and a.submerged==screen.water_filter_active,"shallow water filter "+str(y))
	panel.jump_to(4)
	for dir in [1,-1]:
		for i in range(1,225):
			var old:Vector2=a.position
			a.position.x+=dir*10
			grid.after_move(a,old)
			env.step(a,1.0/60)
			check(a.position.x==old.x+dir*10 and not a.cliff_fall and a.submerged and absf(grid.altitude(a)-grid.ground(a.position))<10,"water crossing "+str(old))
	check(not w.city.route(Vector2(1160,2440),Vector2(2400,2440)).is_empty(),"AI underwater route")
	panel.jump_to(5)
	b.position=Vector2(2400,2180)
	panel.reset_units()
	check(a.submerged and b.submerged and grid.altitude(b)==-10,"reset preserves water depth")
	check(fire(w,a,b) and fire(w,b,a),"deep and shallow exchange at lip")
	b.position=Vector2(2400,2082)
	check(fire(w,a,b) and fire(w,b,a),"ten unit depth difference permits fire away from shore")
	b.position=Vector2(920,1130)
	panel.reset_units()
	var fx=load("res://scripts/ui/screen_effects.gd")
	panel.jump_to(3)
	a.velocity=Vector2(300,0)
	check(fx.airflow_strength(a)==0,"no high air at 60")
	a.abilities.flying=true
	a.elevation=11
	check(is_equal_approx(fx.airflow_strength(a),0.5),"partial airflow at 70")
	a.elevation=21
	check(is_equal_approx(fx.airflow_strength(a),1.0),"full airflow at 80")
	a.abilities.flying=false
	panel.jump_to(1)
	check(not a.submerged,"leave water")
	a.position=Vector2(920,960)
	b.position=Vector2(920,1130)
	a.presentation_active=true
	b.presentation_active=true
	var base_muzzle:Vector2=b.visual.muzzle_position(b.slot)
	for tick in 75:screen._scale_by_height(1.0/60)
	check(is_equal_approx(b.visual.scale.x,2.6),"plain stays at baseline viewed from above")
	check(is_equal_approx(a.visual.scale.x,2.6*1.1),"player grows at +20")
	b.position=Vector2(1930,960)
	screen._scale_by_height(1.0/60)
	check(b.visual.scale.x>2.6 and b.visual.scale.x<2.7,"first frame grows smoothly")
	for tick in 75:screen._scale_by_height(1.0/60)
	check(is_equal_approx(b.visual.scale.x,2.6*1.2),"unit grows at +40")
	check(base_muzzle.is_equal_approx(b.visual.muzzle_position(b.slot)-(b.position-Vector2(920,1130))),"visual size cannot move combat muzzle")
	a.position=Vector2(3100,960)
	for tick in 75:screen._scale_by_height(1.0/60)
	check(is_equal_approx(a.visual.scale.x,2.6*1.3) and is_equal_approx(b.visual.scale.x,2.6*1.2),"moving viewer up does not shrink lower unit")
	a.position=Vector2(920,960)
	b.position=Vector2(920,1130)
	for tick in 75:screen._scale_by_height(1.0/60)
	check(grid.sight(a,b) and grid.sight(b,a),"edge-to-edge")
	check(not env.melee_contact(a,b),"melee cannot span cliff")
	check(fire(w,a,b) and fire(w,b,a),"real projectiles in both directions")
	b.position.y=1360
	check(fire(w,a,b) and fire(w,b,a),"low unit at range and upper lip exchange fire")
	check(not fire(w,b,a,Vector2(920,1200)),"flat aim cannot hit upper lip")
	check(not fire(w,a,b,Vector2(920,1020)),"level shot does not descend into the basin")
	a.position.y=810
	check(not fire(w,a,b) and not fire(w,b,a),"upper interior blocks real projectiles both ways")
	a.position.y=960
	var low := Vector2(920,1360)
	var empty_weapon=b.model.weapons.filter(func(item):return item.has("projectile") and not item.get("type","")=="melee")[0].duplicate(true)
	empty_weapon.projectile.spreadAngle=0
	empty_weapon.projectile.speedVariation=0
	empty_weapon.tuning.speed=1200
	empty_weapon.tuning.range=1000
	var muzzle := Vector2(1120,1360)
	for aim_y in [1200,820]:
		b.order_target=Vector2(1120,aim_y)
		w.projectile_system.fire(b,muzzle,Vector2.UP,empty_weapon)
		var round=w.projectile_system.active[0]
		b.order_target=Vector2(1120,820 if aim_y==1200 else 1200)
		for i in 30:w.projectile_system.step(1.0/60)
		check(w.projectile_system.active.is_empty() and is_equal_approx(round.position.y,1040.0 if aim_y==1200 else 890.0),"empty terrain and fixed aim after firing "+str(aim_y))
	check(grid.shot_range(low,Vector2.UP,1200,0,0)==320,"empty wall stops level shot")
	check(grid.shot_range(low,Vector2.UP,1200,0,20)==470,"empty upper lip limits uphill shot")
	var scope_stop: Vector2 = w.projectile_system.scope_endpoint(b,muzzle,Vector2(1120,820))
	check(is_equal_approx(scope_stop.y,890),"scope stops at the accessible cliff edge")
	check(grid.shot_range(low,Vector2.UP,180,0,20)==180,"terrain never increases weapon range")
	check(is_equal_approx(grid.shot_range(low,Vector2(1,-2).normalized(),1200,0,0),320*sqrt(1.25)),"oblique wall crossing")
	check(grid.shot_range(low,Vector2.UP,1200,0,80)==1200,"air lock ignores cliff")
	check(grid.shot_range(Vector2(800,800),Vector2.RIGHT,1200,20,20)==880,"horizontal lane through ramp hits higher terrain")
	panel.reset_units()
	b.position.y=1130
	var shot=load("res://scripts/components/projectile_system.gd").Shot.new()
	shot.owner=a
	shot.firing_point=a.position
	shot.firing_height=20
	check(shot.reaches(b),"exposed projectile")
	a.position.y=810
	check(not grid.sight(a,b) and not grid.sight(b,a) and env.silhouette(a,b),"upper behind lip")
	check(shot.reaches(b),"launch location retained")
	a.position.y=960
	b.position.y=1260
	check(grid.sight(a,b) and grid.sight(b,a) and shot.reaches(b),"lower need not approach lip")
	b.abilities.flying=true
	for i in 130:env.step(b,1.0/60)
	check(is_equal_approx(grid.altitude(b),80.0) and grid.sight(a,b) and grid.sight(b,a) and shot.reaches(b),"flight visible and targetable")
	b.abilities.flying=false
	b.elevation=1
	a.position=Vector2(920,1038)
	a.elevation=1
	grid.after_move(a,Vector2(920,1042))
	check(a.position.y==1042,"wall blocks uphill walking")
	screen.altitude_zoom=1.0
	for x in [920,1930,3090]:
		a.position=Vector2(x,1042)
		grid.after_move(a,Vector2(x,1038))
		var start_z:float=grid.altitude(a)
		check(a.cliff_fall and start_z>=20 and a.elevation==1,"no upward pop on cliff exit")
		var last_size:float=grid.model_scale(a)
		var stable:=true
		for tick in 120:
			env.step(a,1.0/60)
			screen._process(1.0/60)
			stable=stable and is_equal_approx(screen.altitude_zoom,1.0) and is_equal_approx(a.visual.position.y,-1.0) and grid.model_scale(a)<=last_size
			last_size=grid.model_scale(a)
		check(stable and not a.cliff_fall and grid.altitude(a)==0,"steady view throughout fall "+str(x))
	a.boosting=true
	for diff in [10,11]:
		a.position=Vector2(920,1038)
		a.elevation=21-diff
		grid.after_move(a,Vector2(920,1042))
		check((a.position.y==1038)==(diff==10),"climb delta "+str(diff))
	a.position=Vector2(1201,400)
	a.elevation=5
	grid.after_move(a,Vector2(1198,400))
	check(a.cliff_fall and grid.altitude(a)==24,"boost leaves lip at takeoff height")
	for i in 24:env.step(a,1.0/60)
	check(a.elevation==5 and grid.altitude(a)<24,"glide keeps normal boost clearance")
	a.position.x=1322
	grid.after_move(a,Vector2(1318,400))
	check(a.position.x==1322 and not a.cliff_fall,"short gap reached")
	a.boosting=false
	a.elevation=1
	for x in range(320,4100,10):
		a.position=Vector2(x,880)
		grid.after_move(a,Vector2(x-10,880))
		env.step(a,1.0/60)
		check(a.position.x==x,"ramp blocked at "+str(x))
	check(grid.altitude(a)==60,"ramp reaches 60")
	check(not w.city.route(Vector2(1200,1500),Vector2(3100,880)).is_empty(),"AI ramp route")
	w.effects.clear()
	w.propulsion_fx.step(2.0)
	panel.jump_to(2)
	b.position=Vector2(1930,1130)
	a.position.y=950
	screen.zoom_level=0.61
	screen.displayed_zoom=0.61
	for i in 4:w._physics_process(1.0/60)
	await capture("terraces")
	a.position.y=820
	b.position.y=1390
	for i in 4:w._physics_process(1.0/60)
	check(b.silhouette and b.visual.modulate.a<0.6,"screen translucency")
	await capture("blocked")
	panel.jump_to(0)
	a.position=Vector2(1930,1290)
	w.camera.position=a.position
	screen.altitude_zoom=1.0
	for i in 4:w._physics_process(1.0/60)
	await capture("uphill")
	panel.jump_to(3)
	a.position=Vector2(3100,970)
	b.position=Vector2(3400,1130)
	w.camera.position=a.position
	w.camera.reset_smoothing()
	for i in 4:w._physics_process(1.0/60)
	await capture("absolute-height")
	panel.jump_to(4)
	a.position=Vector2(1880,2150)
	for i in 4:w._physics_process(1.0/60)
	await capture("pool")
	var shallow = a.visual.material
	check(shallow is ShaderMaterial and shallow.get_shader_parameter("depth")==10.0,"shallow hull shading")
	check(a.visual.sprite_pool[0].use_parent_material and not a.plate.use_parent_material,"only hull sprites inherit water material")
	check(b.visual.material==null,"dry unit stays dry when viewed from water")
	screen.zoom_level=screen.MAX_BATTLE_ZOOM
	screen.displayed_zoom=screen.zoom_level
	panel.jump_to(4)
	for i in 4:w._physics_process(1.0/60)
	await capture("shallow-detail")
	panel.jump_to(5)
	a.position=Vector2(2040,2440)
	for i in 4:w._physics_process(1.0/60)
	check(a.visual.material!=null and a.visual.material!=shallow and a.visual.material.get_shader_parameter("depth")==20.0,"deep shading without silhouette change")
	await capture("deep")
	panel.jump_to(0)
	for i in 4:w._physics_process(1.0/60)
	check(a.visual.material==null and a.visual.modulate==Color.WHITE,"unmodified paint on shore")
	await capture("dry-detail")
	panel.jump_to(4)
	for i in 4:w._physics_process(1.0/60)
	check(a.visual.material==shallow,"reuses shallow material")
	panel.set_open(true)
	await capture("panel")
	for slot in [6,7]:
		var enemy=panel.spawn_enemy(b.config,slot)
		check(enemy.over_water and enemy.submerged and grid.altitude(enemy)==(-10 if slot==6 else -20),"spawn in water "+str(slot))
	screen.queue_free()
	await process_frame
	session.select_map("ODESSA_01")
	check(preload("res://scripts/maps/battle_relief.gd").for_map(session.city)==null,"Odessa unchanged")
	print("RELIEF ",checks," checks ",failures," failures")
	quit(failures)
