extends SceneTree
var errors := 0

func _initialize():call_deferred("run")
func check(ok:bool,msg:String):
	print("PASS " if ok else "FAIL ",msg)
	if not ok:errors+=1

func run():
	var s=root.get_node("Session")
	var previous = s.settings.cameraFollow
	if not FileAccess.file_exists("user://settings.json"):check(previous=="edge","edge follow by default")
	s.settings.cameraFollow="edge"
	s.reset_formation()
	s.create_room()
	s.room.team_size=1
	s.room.enemies=1
	var display=SubViewport.new()
	display.size=Vector2i(1600,900)
	display.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(display)
	var screen=load("res://scenes/battle/battle_screen.tscn").instantiate()
	display.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	var w=screen.world
	w.set_physics_process(false)
	w.suspended=false
	var a=w.player
	a.set_deployment_pending(false)
	a.position=Vector2(2200,1600)
	a.entry_remaining=0
	screen.deploying=false
	screen.deployment.hide()
	screen.intro_remaining=0
	screen.touch_mode=false
	w.camera.position=a.position
	w.camera.make_current()
	await process_frame
	await process_frame
	var half_size = screen.get_viewport_rect().size*0.5
	var pointer=InputEventMouseMotion.new()
	var settings=load("res://scenes/shared/settings.tscn").instantiate()
	display.add_child(settings)
	await process_frame
	await process_frame
	var mobile=settings.tabs.get_node("MobileBindings/AutoLock")
	var gamepad=settings.tabs.get_node("GamepadBindings/AutoLock")
	mobile.button_pressed=true
	gamepad.button_pressed=false
	check(s.settings.mobileAutoLock and not s.settings.gamepadAutoLock,"separate mobile and controller auto-lock preferences")
	mobile.button_pressed=false
	gamepad.button_pressed=true
	var mode=settings.tabs.get_node("Visual/CameraRow/Mode")
	check(mode.item_count==3 and mode.selected==1 and mode.is_visible_in_tree(),"three choices and edge selected")
	check(settings.get_rect().encloses(mode.get_global_rect()),"camera control fits settings")
	mode.select(0)
	mode.item_selected.emit(0)
	var saved=JSON.parse_string(FileAccess.get_file_as_string("user://settings.json"))
	check(saved.gamepadAutoLock and not saved.mobileAutoLock,"separate auto-lock settings persist")
	gamepad.button_pressed=false
	check(saved.cameraFollow=="fixed" and s.settings.cameraFollow=="fixed","settings apply immediately and persist")
	settings.queue_free()
	await process_frame
	pointer.position=half_size * Vector2(1.99,1.0)
	display.push_input(pointer,true)
	screen._update_aim_pan(0.1)
	check(screen.scope_pan.is_zero_approx(),"fixed camera stays centered")
	s.set_setting("cameraFollow","edge")
	w.camera.zoom=Vector2.ONE/screen.view_shrink
	for axis in [Vector2(0.5,0.49),Vector2(-0.49,-0.5),Vector2(0.1,0)]:
		pointer.position=half_size*(Vector2.ONE+axis)
		display.push_input(pointer,true)
		screen._update_aim_pan(0.1)
		check(screen.scope_pan.is_zero_approx(),"central half is still")
	pointer.position=half_size*Vector2(1.75,1.19)
	display.push_input(pointer,true)
	for i in 120:screen._update_aim_pan(0.016)
	check(screen.scope_pan.distance_to(Vector2(50,0))<0.1,"gentle outer onset with independent vertical dead zone")
	var enemy=w.actors[1]
	screen.lock_target=enemy
	for i in 60:
		enemy.position=a.position+Vector2(-500+i*15,400)
		screen._update_aim_pan(0.016)
	check(screen.scope_pan.distance_to(Vector2(50,0))<0.1,"target movement cannot steer the camera")
	screen.lock_target=null
	pointer.position=Vector2.ZERO
	display.push_input(pointer,true)
	var before=screen.scope_pan
	screen._update_aim_pan(0.016)
	check(screen.scope_pan.distance_to(before)<=900*0.65*0.016+0.01,"speed limited on fast reversal")
	for i in 120:screen._update_aim_pan(0.016)
	check(screen.scope_pan.distance_to(Vector2(-200,-135))<0.1,"25 percent horizontal and 30 percent vertical")
	screen.touch_mode=true
	screen.stick_aim_offset=Vector2(650,100)
	for i in 120:screen._update_aim_pan(0.016)
	check(screen.scope_pan.distance_to(Vector2(50,0))<0.1,"edge tracking stable for stick input")
	screen.touch_mode=false
	s.set_setting("cameraFollow","full")
	pointer.position=half_size * Vector2(1.99,1.0)
	display.push_input(pointer,true)

	check(screen.aim_screen_position().distance_to(pointer.position)<1,"desktop reticle at right edge")
	for zoom in [0.4,0.8,1.5]:
		w.camera.zoom=Vector2.ONE*zoom/screen.view_shrink
		screen.scope_pan=Vector2.ZERO
		screen._update_aim_pan(0.016)
		check(screen.scope_pan.x>0 and screen.scope_pan.x<half_size.x*0.495/zoom,"smooth acceleration")
		for i in 120:screen._update_aim_pan(0.016)
		w.camera.offset=screen.scope_pan
		w.camera.reset_physics_interpolation()
		w.camera.force_update_scroll()
		await physics_frame
		await physics_frame
		await process_frame

		var expected=half_size.x*0.495/zoom
		check(absf(screen.scope_pan.x-expected)<0.1,"desktop look ahead at "+str(zoom))
		check(screen.world_to_hud(a.position).distance_to(half_size*Vector2(0.505,1.0))<2,"player remains at quarter screen")
		check(screen.world_to_hud(screen._aim_world_position()).distance_to(pointer.position)<1,"aim projects under mouse")
	screen.touch_mode=true
	screen.stick_aim_offset=Vector2(300,150)
	for i in 90:
		screen._update_aim_pan(0.016)
		w.camera.offset=screen.scope_pan
	check(screen.scope_pan.distance_to(Vector2(100,75))<0.1 and screen._aim_world_position().distance_to(a.position+Vector2(300,150))<0.1,"stick aim remains stable")
	screen.stick_aim_offset=Vector2(2000,-2000)
	for i in 90:screen._update_aim_pan(0.016)
	check(screen.scope_pan.distance_to(half_size*Vector2(1,-2)/3.0)<0.1,"both axes clamped")
	a.configure(s.default_config("EMS_10_1"))
	for i in a.model.weapons.size():
		if a.model.weapons[i].get("category","")=="sniper":a.slot=i;break
	s.settings.cameraFollow="fixed"
	screen.scoped=true
	screen.stick_aim_offset=Vector2(300,0)
	var gain=float(a.weapon_data().get("scopeViewMultiplier",0.8))
	for i in 90:screen._update_aim_pan(0.016)
	check(screen.scoped and absf(screen.scope_pan.x-300*gain/(1+gain))<0.1,"sniper uses its own gain once")
	for zoom in [0.4,1.0,1.5]:
		w.camera.zoom=Vector2.ONE*zoom/screen.view_shrink
		for follow in ["fixed","edge","full"]:
			s.settings.cameraFollow=follow
			screen.scope_pan=Vector2(480/zoom,0)
			screen._toggle_lock()
			screen._update_aim_pan(0.016)
			var goal:float=100.0 if follow=="full" else half_size.x*screen._edge_pan_axis(300*zoom/half_size.x,screen.EDGE_PAN.x,true)/zoom if follow=="edge" else 0.0
			var normal_rate:=8.0 if follow=="full" else 6.0
			var travel:float=(480/zoom-goal)*(1-exp(-0.032*normal_rate))
			if follow!="full":travel=minf(travel,half_size.y*2*0.65*0.032/zoom)
			check(absf(screen.scope_pan.x-(480/zoom-travel))<0.01,"twice the closing speed "+follow+" at "+str(zoom))
			for i in 130:screen._update_aim_pan(0.016)
			check(absf(screen.scope_pan.x-goal)<0.01 and screen.scope_return_travel==0,"normal follow restored "+follow+" at "+str(zoom))
			screen._toggle_lock()
			screen._update_aim_pan(0.016)
			check(absf(screen.scope_pan.x-lerpf(goal,300*gain/(1+gain),1-exp(-0.016*8)))<0.01,"opening unchanged "+follow+" at "+str(zoom))
	s.settings.cameraFollow="fixed"
	screen.tactical.show()
	for i in 90:screen._update_aim_pan(0.016)
	check(screen.scope_pan.length()<0.1,"map UI does not drive aim camera")
	screen.tactical.hide()
	screen.deploying=true
	screen._update_aim_pan(0.01)
	check(screen.scope_pan.is_zero_approx(),"deployment clears pan")
	s.set_setting("cameraFollow",previous)
	display.queue_free()
	await process_frame
	print("CAMERA failures=",errors)
	quit(errors)
