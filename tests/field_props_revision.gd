extends SceneTree

var failures := 0
var world
var screen
var actor
var support

func _initialize():
	call_deferred("run")

func check(ok, description):
	if not ok:
		failures += 1
		print("FAIL ", description)
	else:
		print("PASS ", description)

func step(count, command := {}):
	for i in count:
		world._apply_command(actor,command)
		support.step(1.0/60)
		world.elapsed += 1.0/60
		actor.visual.update_pose(1.0/60)

func black_edge(image: Image) -> bool:
	for y in range(1,63):
		for x in range(1,63):
			var c := image.get_pixel(x,y)
			if c.a == 0: continue
			var edge := false
			for d in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
				if image.get_pixel(x+d.x,y+d.y).a == 0: edge = true
			if c.a != 1.0 or edge != (c == Color.BLACK): return false
	return true

func snapshot(label):
	if DisplayServer.get_name()=="headless" or "--shots" not in OS.get_cmdline_user_args(): return
	screen.set_process(false)
	screen.hud.hide()
	world.camera.position = actor.position+Vector2(44,0)
	world.camera.offset = Vector2.ZERO
	world.camera.zoom = Vector2.ONE*2.4
	world.camera.reset_physics_interpolation()
	world.camera.reset_smoothing()
	world.camera.force_update_scroll()
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().get_region(Rect2i(400,194,480,332)).save_png("res://Tester/FieldProps/"+label+".png")

func run():
	preload("res://scripts/training/training_session.gd").prepare()
	screen=load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	world=screen.world
	screen.set_physics_process(false)
	world.set_physics_process(false)
	world.ai_enabled=false
	support=world.strategic
	actor=world.player
	var session=root.get_node("Session")
	var open_case=load("res://assets/shared/field/ammo_pack.png").get_image()
	check(open_case.get_size()==Vector2i(64,64) and open_case.get_used_rect()==Rect2i(13,14,37,37),"open case includes lid above the tray")
	check(open_case.get_pixel(19,37).r8==249 and open_case.get_pixel(19,37).g8==205,"open case exposes brass rounds")
	for id in ["ammo_pack_closed","mine","mine_safe","cargo","cargo_held","strategic","strategic_active","strategic_held"]:
		var tex=load("res://assets/shared/field/"+id+".png")
		var rect=tex.get_image().get_used_rect()
		check(tex.get_size()==Vector2(64,64) and rect.has_point(Vector2i(32,32)) and rect.size.x<45 and rect.size.y<=30,id+" canvas and visible bounds")
		check(black_edge(tex.get_image()),id+" one pixel black edge")
		if id=="ammo_pack_closed": check(rect.size.x==open_case.get_used_rect().size.x and rect.size.y==20,"closed case matches open tray width")
		if id.ends_with("_held"): check(rect.size.y<=15,id+" slim profile")
	var panel=screen.training_panel
	panel.switch_player(session.default_config("RGM_79"))
	actor.position=Vector2(2100,1500)
	actor.visual.rotation=0
	actor.facing=0
	actor.reset_physics_interpolation()
	world.spatial.rebuild(world.actors)
	support.training=false
	check(not support.spawn_crate(),"no cargo in normal matches")
	support.training=true
	panel.set_open(true)
	panel.place_crate()
	step(2)
	var box=support.training_crate
	check(box!=null and not panel.visible and box.highlight and box.freight,"training panel creates nearby cargo")
	if box==null: quit(1);return
	check(support.devices.is_empty() and support.ray(actor.position,Vector2.RIGHT,200)[0]==null,"no bomb targeting or strategic replication")
	await snapshot("cargo_ground")
	step(1,{"interact":true})
	step(31)
	check(actor.cargo==box and box.grip==1 and box.sprite()==box.FREIGHT_HELD,"pick up and carry")
	check(not support.spawn_crate(),"no duplication while carrying")
	await snapshot("cargo_held")
	# Translate the same arm pose; the idle animation itself moves the grip.
	box.sync_grip(actor.visual)
	var pos=box.position
	actor.position+=Vector2.RIGHT*64
	box.sync_grip(actor.visual)
	check(box.position.distance_to(pos+Vector2.RIGHT*64)<1,"follows arm")
	step(1,{"interact":true})
	step(32)
	check(actor.cargo==null and box.sprite()==box.FREIGHT and box.fuse<0 and box.position.x>actor.position.x,"interact places upright")
	for key in ["fire","secondary","drop_device"]:
		step(1,{"interact":true})
		step(32)
		check(box.carrier==actor,"can lift again before "+key)
		step(1,{key:true})
		step(72)
		check(actor.cargo==null and box.fuse<0 and not box.planting and support.bursts.is_empty(),"safe drop via "+key)
	step(1,{"interact":true})
	step(32)
	actor.broken_parts.rightArm=true
	step(1)
	check(box.carrier==null and support.nearby(actor)==null,"broken arm drops cargo and prevents pickup")
	actor.broken_parts.erase("rightArm")
	panel.reset_units()
	check(support.training_crate==null and actor.cargo==null,"reset removes training prop")
	actor.position=Vector2(2100,1500)
	actor.facing=0
	actor.visual.rotation=0
	actor.reset_physics_interpolation()
	var bomb=support.spawn(actor.position+Vector2.RIGHT*100)
	step(2)
	check(bomb.sprite()==bomb.UPRIGHT,"unarmed caps")
	await snapshot("device_ground")
	step(1,{"interact":true})
	step(31)
	check(bomb.sprite()==bomb.HELD,"carried device")
	await snapshot("device_held")
	step(95,{"fire":true})
	check(bomb.sprite()==bomb.ACTIVE and bomb.fuse>0,"fuse reveals pink sockets")
	await snapshot("device_active")
	support.reset()
	var fields=world.projectile_system.modules.fields
	var spec={"kind":"mine","duration":10,"arming":1.0,"proximity":60.0,"radius":95.0}
	var point=actor.position+Vector2(90,-30)
	fields.spawn(actor,{"id":"practice_mine"},point,spec,false)
	fields.step(1.1)
	fields.spawn(actor,{"id":"practice_mine"},point+Vector2.DOWN*60,spec,false)
	await snapshot("mines")
	var enemy=world.actors[1]
	enemy.position=point
	world.spatial.rebuild(world.actors)
	fields.step(0.5)
	check(fields.zones[0].burst and not fields.zones[1].burst,"only the armed mine detonates")
	fields.zones.clear()
	await check_items(panel,session,fields,enemy)
	var audio=root.get_node("GameAudio")
	audio.enabled=true
	for id in ["RX_75","RX_75R","RMV_1","RTX_440","MS_06V","YMT_05","MTank","Type61A5"]:
		panel.switch_player(session.default_config(id))
		actor.velocity=Vector2(90,0)
		actor.in_space=false
		actor.elevation=1
		actor.boosting=false
		actor.motor._footsteps(1.2,true)
		audio.update_engines([actor],actor.position)
		await process_frame
		var index:int=audio.engine_owners.find(actor.actor_id)
		check(actor.motor.foot_clock==0 and index>=0 and audio.engines[index].bus==&"Footsteps" and audio.engines[index].stream==audio.engine_streams.get("res://assets/sounds/TankFoot_1.ogg"),id+" tracks without walking sounds")
	var starts=audio.engine_play_starts
	for i in 15: audio.update_engines([actor],actor.position)
	check(starts==audio.engine_play_starts,"continuous motion does not restart recording")
	actor.velocity=Vector2.ZERO
	audio.update_engines([actor],actor.position)
	await create_timer(0.12).timeout
	check(audio.engines.all(func(voice):return not voice.playing),"stop fades out")
	await physics_frame
	world.is_authority=false
	actor.velocity=Vector2.RIGHT*98
	world._physics_process(0.05)
	check(audio.engine_owners.has(actor.actor_id),"guest listener updates tracks before authority gate")
	world.is_authority=true
	panel.switch_player(session.default_config("RX_75"))
	actor.velocity=Vector2(75,0)
	actor.boosting=true
	audio.update_engines([actor],actor.position)
	var idx:int=audio.engine_owners.find(actor.actor_id)
	check(idx>=0 and audio.engines[idx].bus==&"Propulsion","boost replaces tracks")
	panel.switch_player(session.default_config("RGM_79"))
	check(not actor.motor.track_audio,"normal MS remains on walk events")
	audio.stop_battle()
	screen.queue_free()
	await process_frame
	print("FIELD PROPS failures=",failures)
	quit(failures)

func check_items(panel,session,fields,enemy):
	panel.reset_units()
	actor.position=Vector2(2100,1500)
	actor.facing=0
	actor.entry_remaining=0
	enemy.position=Vector2(2700,1500)
	world.spatial.rebuild(world.actors)
	panel.set_open(true)
	panel.place_field("ammo_pack")
	check(not panel.visible and fields.zones.size()==1,"place ammo pack from the range panel")
	var pack=fields.zones[0]
	check(fields.lid_height(pack.age)==16,"lid is closed on touchdown")
	await snapshot("ammo_touchdown")
	fields.step(0.09)
	check(fields.lid_height(pack.age) in range(1,16),"lid rises from the front")
	await snapshot("ammo_lifting")
	fields.step(0.04)
	check(fields.lid_height(pack.age)==0,"lid passes its hinge edge-on")
	await snapshot("ammo_hinge")
	fields.step(0.04)
	check(fields.lid_height(pack.age) in range(-15,0),"lid falls behind the rounds")
	await snapshot("ammo_opening")
	fields.step(0.08)
	check(fields.lid_height(pack.age)==-16 and fields.lid_height(12.0)==-16,"lid stays open")
	await snapshot("ammo_pack")
	actor.position=pack.point
	world.spatial.rebuild(world.actors)
	fields.step(0.12)
	world._apply_command(actor,{"interact":true})
	check(not pack.burst,"full reserves leave pack intact")
	var arms=actor.arsenal
	var before=arms.reserves.duplicate()
	arms.reserves.fill(0)
	var feed=0
	for i in before.size():
		if before[i]>0:
			feed+=1
			arms.heats[i]=32.0
			arms.reloads[i]=0.5
	var magazine=actor.ammo.duplicate()
	var heat=arms.heats.duplicate()
	var reloads=arms.reloads.duplicate()
	actor.elevation=18
	fields.step(0.12)
	world._apply_command(actor,{"interact":true})
	check(not pack.burst,"flyover does not pick up ammunition")
	actor.elevation=1
	world.is_authority=false
	fields.step(0.12)
	world._apply_command(actor,{"interact":true})
	check(not pack.burst,"guest cannot grant itself ammo")
	world.is_authority=true
	fields.step(0.12)
	check(not pack.burst and arms.reserves.all(func(n):return n==0),"walking over a pack is not an interaction")
	screen._update_interaction()
	check(screen.focused_pack and screen.interaction_prompt.visible,"pack prompt near a usable pack")
	world._apply_command(actor,{"interact":true})
	var expected=before.map(func(n):return ceili(n*0.25))
	check(pack.burst and feed>=2 and arms.reserves==expected,"one pickup adds one quarter of all finite reserves rounded up")
	check(actor.ammo==magazine and arms.heats==heat and arms.reloads==reloads,"pack leaves magazines heat and reload timers alone")
	fields.step(0.4)
	check(fields.zones.is_empty() and arms.reserves==expected,"no repeated pickup")
	for i in before.size(): arms.reserves[i]=maxi(0,before[i]-1)
	check(arms.collect_ammo_pack() and arms.reserves==before,"reserve cap")
	var ally=panel.spawn_ally(session.default_config("RGM_79"),0)
	ally.entry_remaining=0
	ally.position=actor.position+Vector2(0,100)
	actor.arsenal.reserves.fill(0)
	ally.arsenal.reserves.fill(0)
	world.spatial.rebuild(world.actors)
	panel.place_field("ammo_pack")
	actor.position=fields.zones[0].point+Vector2(0,15)
	ally.position=fields.zones[0].point-Vector2(0,15)
	world.spatial.rebuild(world.actors)
	fields.step(0.12)
	check(fields.lid_height(fields.zones[0].age)>0,"pickup allowed while opening")
	world._apply_command(actor,{"interact":true})
	world._apply_command(ally,{"interact":true})
	check((arms.reserves==expected)!=(ally.arsenal.reserves==expected),"a shared pickup grants only once")
	panel.reset_units()
	actor.position=Vector2(2100,1500)
	actor.facing=0
	actor.invulnerable=0
	actor.entry_remaining=0
	panel.place_field("mine")
	var mine=fields.zones[0]
	var outside=panel.spawn_ally(session.default_config("RGM_79"),0)
	enemy.position=mine.point+Vector2(0,-30)
	ally.position=mine.point+Vector2(0,135)
	outside.position=mine.point+Vector2(0,-151)
	actor.position=mine.point+Vector2(-79,0)
	world.spatial.rebuild(world.actors)
	var old=[actor.hp,ally.hp,enemy.hp,outside.hp]
	fields.step(0.8)
	check(not mine.burst,"mine safe during arming")
	actor.elevation=20
	fields.step(0.25)
	check(not mine.burst,"friendly next to mine and ground opponent at 135 cannot trigger it, airborne unit ignored")
	actor.elevation=1
	fields.step(0.14)
	check(mine.burst and actor.hp<old[0] and actor.dp>0,"triggering unit takes shell and DP damage")
	check(ally.hp<old[1] and ally.dp>0 and ally.hp==actor.hp and ally.dp==actor.dp,"same area damage and DP outside proximity but within blast")
	check(enemy.hp==old[2] and outside.hp==old[3],"no team or out-of-blast damage")
	var after=actor.hp
	fields.step(0.4)
	check(actor.hp==after and fields.zones.is_empty(),"mine only hits once")
	panel.place_field("ammo_pack")
	panel.reset_units()
	check(fields.zones.is_empty(),"range reset removes packs")
