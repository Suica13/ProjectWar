extends SceneTree
var failures := 0
var checks := 0
var world
var screen
var sys
var a

func check(ok,label):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",label)
	else:print("PASS ",label)

func _initialize():call_deferred("run")

func snap(label):
	if DisplayServer.get_name()=="headless" or not OS.get_cmdline_user_args().has("--shots"):return
	for i in 4:await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://Tester/strategic-"+label+".png")

func advance_raid(duration:float):
	while duration>0:
		var dt = minf(duration,1.0/60)
		sys.step(dt)
		world.advance_lifetimes(world.effects,dt,world.effect_pool)
		world.combat_fx.queue_redraw()
		duration -= dt

func tick(n, input={}):
	for i in n:
		world._apply_command(a,input)
		sys.step(1.0/60)
		world.elapsed+=1.0/60
		a.visual.update_pose(1.0/60)

func click(node,pos):
	var event=InputEventMouseButton.new()
	event.button_index=MOUSE_BUTTON_LEFT
	event.pressed=true
	event.position=node.get_global_transform_with_canvas()*pos
	root.push_input(event,true)
	event=event.duplicate()
	event.pressed=false
	root.push_input(event,true)
	await process_frame

func run():
	create_timer(100).timeout.connect(func():quit(2))
	var session=root.get_node("Session")
	var audio=root.get_node("GameAudio")
	preload("res://scripts/training/training_session.gd").prepare()
	screen=load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	world=screen.world
	screen.set_physics_process(false)
	world.set_physics_process(false)
	world.ai_enabled=false
	sys=world.strategic
	a=world.player
	var ui=screen.support_ui
	print("buildings ",world.city.buildings.size()," hq ",world.city.buildings.values().filter(func(b):return b.headquarters).size())
	for id in ["RX_75","RX_75R","MS_06V","RTX_440","MSM_03","MSM_04","Type61","MS_06F","RGM_79"]:
		screen.training_panel.switch_player(session.default_config(id))
		check(sys.eligible(a)==(id in ["RGM_79","MS_06F"]),"eligibility "+id)
	a.position=Vector2(2100,1500)
	a.facing=0
	a.visual.rotation=0
	a.reset_physics_interpolation()
	world.spatial.rebuild(world.actors)
	world.camera.position=a.position
	world.camera.reset_physics_interpolation()
	for i in 6:await process_frame
	var key=InputEventKey.new()
	key.keycode=KEY_M
	key.pressed=true
	screen._input(key)
	check(screen.tactical_map.visible,"M tactical map")
	await snap("map")
	var deck=screen.tactical_map.get_node("Column/Body/Support")
	var button=deck.get_node("Support4/CallSupport")
	for i in 5:await process_frame
	print("button ",button.get_global_rect()," map ",ui.map.get_global_rect())
	await click(button,button.size/2)
	check(ui.mode=="device","select strategic button")
	if ui.mode=="":ui.select("device")
	var rect=ui.map.map_rect()
	var bounds := Vector2(ui.map.map.width,ui.map.map.height)
	var base=world.recall_bases(a.team)[0]
	var hq=Vector2(base.x,base.y)
	var loc=sys.device_position(hq,a.team)
	await click(ui.map,rect.position+hq*rect.size/bounds)
	check(sys.devices.size()==1 and not screen.tactical.visible,"request at friendly HQ in training")
	if sys.devices.is_empty():quit(1);return
	var d=sys.devices[0]
	check(d.position.distance_to(loc)<2 and d.position!=hq,"map selects an open spot beside HQ")
	# Bring the generated device to the existing central grip and blast fixtures.
	d.position=a.position+Vector2(100,0)
	tick(2)
	check(d.highlight,"pickup outline")
	screen._acquire_lock(d.position)
	check(screen.lock_target==d,"can lock device")
	await snap("ground")
	screen.lock_target=null
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	screen._input(pad)
	check(not screen.interact_requested and screen.pilot_hold>=0,"pad hold does not pick up a device")
	pad.pressed = false
	screen._input(pad)
	check(screen.interact_requested and screen.pilot_request.is_empty(),"pad tap requests strategic pickup")
	screen.interact_requested=false
	root.get_node("Gamepad").reset()
	key.keycode=KEY_G
	screen._input(key)
	check(screen.interact_requested,"G key dispatch")
	tick(1,{"interact":screen.interact_requested})
	screen.interact_requested=false
	check(a.cargo==d and d.action=="pickup","G starts pickup")
	if a.cargo==null:quit(1);return
	tick(30)
	check(d.action=="" and d.grip==1,"right hand carry")
	for slot in a.model.main_slots:
		a.visual.weapon_slot=int(slot)
		a.visual.update_pose(0)
		check(a.visual.sprites.Body_BeamSaberL.visible and a.visual.energy_sabers.is_empty() and a.visual.last_visibility.heldWeapon=="","stowed GM saber with cargo slot "+str(slot))
		check(not a.visual.active_layers.any(func(layer):return layer.bone in ["RightWeapon","ArmR_WeaponRoot"]),"empty weapon hand during carry "+str(slot))
	a.visual.weapon_slot=a.slot
	check(is_instance_valid(d.arm_layer) and d.z_index<d.arm_layer.z_index+a.visual.z_index+a.z_index,"grip behind right forearm")
	await snap("hand")
	var resting = d.position
	var angle = d.axis
	var travel := 0.0
	var turn := 0.0
	a.visual.moving = true
	for i in 60:
		a.visual.update_pose(1.0/60)
		travel = maxf(travel,d.position.distance_to(resting))
		turn = maxf(turn,absf(angle_difference(angle,d.axis)))
	print("grip travel ",travel," turn ",turn)
	check(travel>0.5,"walking hand moves device relative to body")
	await snap("stride")
	a.visual.moving = false
	a.visual.update_pose(0)
	check(sys.z_index>d.z_index and sys.z_index>450 and sys.z_index<a.plate.z_index,"blast above devices and projectiles, under unit UI")
	tick(59,{"fire":true})
	a.visual.moving=true
	a.visual.update_pose(0)
	var planted_pose = a.visual.current_pose.duplicate(true)
	a.visual.update_pose(0.23)
	check(a.visual.current_pose==planted_pose,"stale motion cannot restart a walk while arming")
	a.visual.moving=false
	check(d.action=="" and d.fuse<0 and d.hold>0.95,"no early animation")
	tick(1)
	check(d.hold==0,"release cancels")
	var right=InputEventMouseButton.new()
	right.pressed=true
	right.button_index=MOUSE_BUTTON_RIGHT
	right.position=Vector2(780,420)
	root.push_input(right,true)
	right=right.duplicate()
	right.pressed=false
	root.push_input(right,true)
	check(ui.drop_pressed,"right mouse dispatch")
	screen._physics_process(1.0/60)
	var accepted=world.commands.get(a.actor_id,{})
	check(accepted.get("drop_device",false),"right mouse survives command transport")
	world.commands.erase(a.actor_id)
	tick(1,accepted)
	check(d.action=="place","manual place animation")
	tick(30)
	check(a.cargo==null and d.fuse<0,"unarmed drop")
	check(d.z_index<a.z_index and d.z_index>-10,"released device under units, above shadows")
	tick(1,{"interact":true})
	tick(30)
	tick(60,{"fire":true})
	check(d.action=="place" and d.fuse<0,"hold then place")
	tick(30)
	check(d.fuse>4.9 and a.cargo==null and sys.nearby(a)==null,"armed countdown")
	if audio.enabled:
		check(audio.feedback.any(func(v):return v.stream!=null and v.stream.resource_path.ends_with("feedback/warning.ogg")),"base warning audio cue")
	await snap("armed")
	screen._toggle_map()
	await snap("armed-map")
	check(sys.visible_signal(d.position),"armed device visible to unjammed radar")
	sys.jam_at(d.position)
	check(not sys.visible_signal(d.position),"jammed signal hidden")
	await snap("armed-jammed")
	sys.remaining=0
	sys.refresh_map()
	screen._close_tactical()
	tick(281)
	d.hit(40000)
	tick(25)
	check(sys.devices.is_empty() and sys.bursts.is_empty(),"disarm by destruction")
	d=sys.spawn(a.position+Vector2(100,0))
	tick(1,{"interact":true})
	tick(30)
	tick(60,{"fire":true})
	d.hit(40000)
	tick(31)
	check(a.cargo==null and sys.bursts.is_empty(),"destroyed before activation")
	var friend=world.actors[1]
	var enemy=world.actors[2]
	var far=world.actors[3]
	friend.team=a.team
	enemy.team=1-a.team
	for unit in world.actors:
		unit.invulnerable=0
		unit.hp=120000
		unit.set_deployment_pending(false)
	friend.hp=1000
	friend.position=a.position+Vector2(100,300)
	enemy.position=a.position+Vector2(1500,0)
	far.position=a.position+Vector2(1501,0)
	var start=world.stats_for(a).points
	d=sys.spawn(a.position)
	d.operator=a
	d.fuse=5
	tick(299)
	check(friend.hp>0,"not before five seconds")
	tick(2)
	if audio.enabled:
		check(audio.feedback.any(func(v):return v is AudioStreamPlayer and v.stream!=null and v.stream.resource_path.ends_with("NukeWeapon_Hit_1.ogg")),"global non-spatial blast sound")
	check(a.hp<120000 and a.hp>20000 and friend.hp>0 and enemy.hp==120000,"damage starts gradually in center")
	tick(32)
	check(friend.hp<=0 and world.stats_for(a).points==start-float(friend.model.cost)/2,"friendly kill penalty")
	check(enemy.hp==120000 and far.hp==120000,"wave has not reached perimeter")
	await snap("blast")
	tick(35)
	check(enemy.hp<120000 and enemy.hp>45000 and a.hp==20000,"edge damage starts after center")
	tick(60)
	check(enemy.hp==45000 and far.hp==120000 and a.hp==20000,"75000 edge, outside safe, 100000 center")
	sys.reset()
	friend.hp=20000
	friend.position=Vector2(850,1500)
	enemy.position=Vector2(1150,1500)
	far.position=Vector2(4400,1500)
	a.position=Vector2(3800,1500)
	world.radar.last_scan=world.elapsed
	world.radar.contacts=PackedVector3Array([Vector3.ZERO,Vector3.ZERO,Vector3(1150,1500,0),Vector3(4400,1500,0)])
	screen._toggle_map()
	for i in 4:await process_frame
	var particle_button=deck.get_node("Support1/CallSupport")
	await click(particle_button,particle_button.size/2)
	check(ui.mode=="field","select particle button")
	await click(ui.map,rect.position+Vector2(300,1500)*rect.size/bounds)
	check(sys.remaining==60 and sys.field.distance_to(Vector2(300,1500))<2,"field placement")
	if sys.remaining==0:sys.jam_at(Vector2(300,1500))
	screen._close_tactical()
	check(world.radar.markers(world).size()==2,"outside sees outside only")
	a.position=Vector2(2100,1500)
	tick(1)
	check(world.radar.markers(world).size()==1,"jammed observer sees only self")
	screen._toggle_map()
	await snap("jam")
	screen._close_tactical()
	await snap("noise")
	screen._open_emergency_page()
	for i in 4: await process_frame
	var recall=screen.emergency_page.get_node("Column/Map")
	check(recall.interference!=null and recall.interference.is_visible_in_tree(),"emergency map interference")
	await snap("recall")
	screen._cancel_emergency_page()
	screen.artillery_slot=0
	screen.artillery_map.open(world,{"range":1600.0,"radius":150.0},false)
	for i in 4: await process_frame
	var arty=screen.artillery_map.map_view
	check(arty.interference!=null and arty.interference.is_visible_in_tree(),"artillery map interference")
	await snap("artillery")
	screen._close_tactical()
	sys.step(60)
	check(sys.remaining==0 and not sys.jammed(a.position),"jam ends")
	screen.training_panel.heal_player()
	a.position=Vector2(2100,1500)
	var gun=a.weapon_data(int(a.model.main_slots[1])).duplicate(true)
	gun.projectile.spreadAngle=0
	gun.tuning.speed=1800
	gun.projectile.speedVariation=0
	world.spatial.rebuild(world.actors)
	var ps=world.projectile_system
	d=sys.spawn(a.position+Vector2(250,0))
	var slot = int(a.model.main_slots[1])
	var control = a.arsenal
	var duration = control.lock_seconds[slot]
	control.lock_seconds[slot] = 0.25
	control.switch_remaining = 0
	a.order_target = d.position
	control._update_lock(slot,0.3)
	check(control.guided_target(slot)==d,"guided lock on device")
	sys.jam_at(a.position)
	control._update_lock(slot,0.3)
	check(control.guided_target(slot)==null and control.lock_progress[slot]==0,"particle field breaks acquisition")
	sys.step(60)
	control.lock_seconds[slot] = duration
	ps.fire(a,a.position+Vector2(75,0),Vector2.RIGHT,gun)
	await physics_frame
	for i in 12:ps.step(1.0/60)
	check(d.hp<40000,"projectile collision")
	var shell=gun.duplicate(true)
	shell.projectile.trackingSeconds=3
	shell.projectile.homingTurnRate=1
	shell.guidance_target=far
	sys.reset()
	sys.jam_at(Vector2(0,1500))
	ps.active.clear()
	ps.fire(a,Vector2(3210,1500),Vector2.LEFT,shell)
	var shot=ps.active.back()
	ps.step(0.016)
	check(shot.target==far,"outside missile keeps homing")
	for i in 9:ps.step(0.016)
	check(shot.target==null,"missile loses guidance upon entry")
	sys.reset()
	ps.step(0.016)
	check(shot.target==null,"no re-lock after exiting field")
	ps.active.clear()
	world.effects.clear()
	screen.score_popup.advance(10,false)
	world.combat_fx.queue_redraw()
	world.camera.position=a.position
	world.camera.reset_physics_interpolation()
	var target=Vector2(2460,1500)
	var raids=sys.raids
	screen._toggle_map()
	for i in 4:await process_frame
	var raid_button=deck.get_node("Support0/CallSupport")
	await click(raid_button,raid_button.size/2)
	check(ui.mode=="bombing","bombing card")
	await snap("raid-map")
	await click(ui.map,rect.position+target*rect.size/bounds)
	check(raids.runs.size()==1 and not screen.tactical.visible,"bombing map target")
	if raids.runs.is_empty():quit(1);return
	var run=raids.runs[0]
	check(run.side==0 and run.dir==1 and raids.planes[0].resource_path.contains("DEPP_ROG"),"EFSF three Depp Rog from left")
	check(is_equal_approx(0.5*raids.GRAVITY*raids.FALL*raids.FALL,raids.HEIGHT),"bomb fall matches aircraft altitude")
	var aligned := true
	for lane in raids.ROWS:
		for col in raids.OFFSETS:
			var sample:Dictionary=run.duplicate()
			sample.time=raids.release_at(lane,col)
			var landed=raids.aircraft(sample,lane)+Vector2.RIGHT*sample.dir*raids.DRIFT
			aligned=aligned and landed.is_equal_approx(raids.landing(sample,lane,col))
	check(aligned,"all projected impacts align with preview after early release")
	check(raids.ROWS.size()==3 and raids.aircraft(run,0).x>raids.aircraft(run,1).x,"wedge flight")
	enemy.hp=40000
	enemy.invulnerable=0
	enemy.position=target
	friend.position=target+Vector2(0,raids.LANE)
	world.spatial.rebuild(world.actors)
	var ally_hp=friend.hp
	var witness=sys.spawn(target+Vector2(0,-raids.LANE))
	advance_raid(-run.time-0.32)
	check(enemy.hp==40000,"no damage on bomb release")
	await snap("depp")
	var lead_hit = raids.release_at(0,0)+raids.FALL
	advance_raid(lead_hit-run.time+0.08)
	check(witness.hp==40000 and enemy.hp<40000,"trailing wingmen hit after the leader")
	advance_raid(raids.release_at(1,0)+raids.FALL-run.time+0.06)
	check(witness.hp==38500 and enemy.hp<40000 and friend.hp==ally_hp,"all three lanes, one impact per bomb, no team damage")
	await snap("impacts")
	advance_raid(8)
	check(raids.runs.is_empty(),"raid leaves map")
	screen.training_panel.switch_player(session.default_config("MS_06F"))
	sys.deploy("bombing",target)
	run=raids.runs[0]
	check(run.side==1 and run.dir==-1 and raids.planes[1].resource_path.contains("DodaiYS"),"Zeon three Dodai YS from right")
	advance_raid(-run.time-0.24)
	await snap("dodai")
	sys.reset()
	check(raids.runs.is_empty(),"reset clears planes and airborne bombs")
	var shots=[]
	a.fired.connect(func(_who,origin,_heading,spec):shots.append([origin,spec.id]))
	for id in ["Type61_SPG","RGM_79DO"]:
		screen.training_panel.switch_player(session.default_config(id))
		for weapon_index in a.model.weapons.size():
			var w=a.model.weapons[weapon_index]
			check(w.id!="EF_RGM_79DO_BR_R","second muzzle has no separate weapon entry")
			if not w.id in ["Common_Mortar_Type61_SPG","EF_RGM_79DO_BR"]:continue
			check(weapon_index in a.model.main_slots,"active slot "+w.id)
			a.slot=weapon_index
			a.visual.weapon_slot=weapon_index
			a.order_target=a.position+Vector2(1450,0)
			a.facing=0
			a.visual.rotation=0
			a.order_fire=false
			a.order_secondary=false
			a.arsenal.reset()
			a.arsenal.switch_remaining=0
			shots.clear()
			check(a.arsenal.trigger(weapon_index),"trigger "+w.id)
			for i in 200:
				a.arsenal.step(1.0/60)
				if not shots.is_empty() and i<30 and id=="RGM_79DO":
					check(shots.size()==2 and is_equal_approx(float(a.arsenal.heats[weapon_index]),float(w.heat.perShot)),"same frame, heat once")
					break
			print(w.id," emitted ",shots)
			if id=="Type61_SPG":
				check(shots.size()==1,"61 SPG single shot")
			else:
				check(shots.size()==2 and shots[0][0].distance_to(shots[1][0])>1,"paired muzzles "+w.id)
	var config=session.default_config("RGM_79DO")
	config.kit="kit_2"
	screen.training_panel.switch_player(config)
	var bazooka=a.model.main_slots[1]
	check(a.model.weapons[bazooka].id=="EF_HypeBazooka" and not a.model.weapons[bazooka].get("simultaneousMounts",false),"bazooka loadout unaffected")
	print("STRATEGY ",checks," failures=",failures)
	quit(1 if failures else 0)
