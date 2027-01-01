extends SceneTree
var failures := 0
var steps := 0
func _initialize(): call_deferred("run")
func check(ok: bool, title: String):
	print("PASS: " if ok else "FAIL: ", title)
	if not ok: failures += 1
func run():
	var session = root.get_node("Session")
	session.reset_formation(); session.create_room(); session.room.team_size=1; session.room.enemies=2
	var screen=load("res://scenes/battle/battle_screen.tscn").instantiate(); root.add_child(screen)
	var world=screen.world; var actor=world.player; var enemy=world.actors[1]
	world.set_physics_process(false); world.ai_enabled=false
	screen.deploying=false; screen.deployment.hide(); screen.message_panel.hide(); screen.intro_remaining=0; world.suspended=false
	actor.configure(session.default_config("RGM_79")); actor.position=Vector2(4000,3000)
	actor.collision_mask=0; actor.collision_layer=0
	actor.feedback.connect(func(_a, event, _details):
		if event=="footstep": steps+=1)
	actor.in_space=true; actor.order_move=Vector2.RIGHT; actor.order_aim=Vector2.RIGHT
	for i in range(120): actor.motor.step(1.0/60)
	check(steps==0,"space movement emits no footsteps")
	actor.visual.update_pose(0.1,false)
	check(actor.visual.current_pose==actor.visual.pose_for("OnMoving",actor.visual.clock),"space ordinary movement uses floating pose")
	actor.order_move=Vector2.ZERO; actor.velocity=Vector2(200,0); actor.in_space=false
	actor.motor.step(0.1); var ground_speed:float=actor.velocity.x
	actor.velocity=Vector2(200,0); actor.in_space=true; actor.motor.step(0.2)
	check(absf(actor.velocity.x-ground_speed)<0.01,"space braking time constant is twice ground")
	actor.position=Vector2(4000,3000); enemy.position=actor.position+Vector2(350,0); enemy.hp=1000
	var closer=world.actors[2]
	closer.set_deployment_pending(false)
	closer.position=actor.position+Vector2(215,0); closer.hp=1000
	enemy.set_deployment_pending(false)
	# This fixture stops physics, so the fog pass never reveals the two targets.
	enemy.set_fog(false,1.0,true)
	closer.set_fog(false,1.0,true)
	world.spatial.rebuild(world.actors)
	screen.touch_mode=true; screen.lock_target=null; screen.displayed_zoom=0.5
	screen._layout(); screen._update_mobile_controls()
	actor.set_deployment_pending(false)
	# A click arrives between physics ticks. Moving the reticle afterwards must
	# not change the locked target, even with a separate physics server.
	screen.set_physics_process(false)
	await process_frame
	screen.stick_aim_offset=enemy.position-actor.position
	screen._toggle_lock()
	screen._toggle_lock()
	await physics_frame
	screen._physics_process(1.0/60)
	check(screen.lock_target==null,"second tap cancels even before next physics tick")
	await process_frame
	screen.stick_aim_offset=enemy.position-actor.position
	screen._toggle_lock()
	screen.stick_aim_offset=closer.position-actor.position
	await physics_frame
	screen._physics_process(1.0/60)
	check(screen.lock_target==enemy,"lock uses point at tap rather than next tick")
	screen.lock_target=null
	screen.stick_aim_offset=Vector2(740,0)
	screen._toggle_lock()
	check(screen.lock_target==null,"touch lock ignores enemies outside the reticle radius")
	screen.stick_aim_offset=enemy.position-actor.position
	var tap=InputEventScreenTouch.new(); tap.position=screen.touch_zones.lock; tap.pressed=true
	check(not enemy.plate_visible(),"enemy label hidden before lock")
	screen._input(tap); tap.pressed=false; screen._input(tap)
	check(screen.lock_target==enemy and enemy.plate_visible() and enemy.role_badge.visible and not closer.plate_visible(),"mobile lock selects the enemy under the reticle over a nearer one")
	check(enemy.role_badge.size==Vector2.ONE*enemy.BADGE_SIZE and enemy.BADGE_SIZE>enemy.BAR_HEIGHT and enemy.role_badge.get_rect().get_center().y==enemy.bar_top+enemy.BAR_HEIGHT/2.0 and enemy.role_badge.get_rect().end.x<enemy.BAR_LEFT,"larger badge centered vertically beside durability")
	check(enemy.BAR_LEFT+enemy.BAR_WIDTH/2.0==0,"durability centered below player ID")
	screen._toggle_lock(); check(screen.lock_target==null and not enemy.plate_visible() and not enemy.role_badge.visible,"mobile unlock hides enemy label")
	check(not screen.touch_layout.bounds.has("auto_lock") and not screen.mobile_controls.has_node("auto_lock"),"no on-screen auto toggle")
	session.settings.mobileAutoLock=true
	session.settings.gamepadAutoLock=false
	screen.stick_aim_offset=Vector2(550,0)
	screen._update_target_lock(0.11,screen._aim_world_position())
	check(screen.lock_target==null,"settings alone cannot acquire a target")
	tap.pressed=true; screen._input(tap); tap.pressed=false; screen._input(tap)
	check(screen.lock_target==enemy,"explicit lock includes target 100 pixels from cursor")
	screen.stick_aim_offset=closer.position-actor.position
	screen._update_target_lock(0.11,screen._aim_world_position())
	check(screen.lock_target==enemy,"automatic lock stays on current opponent")
	enemy.hp=0
	screen._update_target_lock(0.11,screen._aim_world_position())
	check(screen.lock_target==closer,"automatic lock reacquires after kill")
	enemy.hp=1000
	tap.pressed=true; screen._input(tap); tap.pressed=false; screen._input(tap)
	screen._update_target_lock(0.11,screen._aim_world_position())
	check(screen.lock_target==null,"second press stops lock")
	screen.stick_aim_offset=enemy.position-actor.position
	screen._toggle_lock()
	enemy.hp=0; closer.hp=0
	screen._update_target_lock(0.11,screen._aim_world_position())
	enemy.hp=1000; closer.hp=1000
	screen._update_target_lock(0.11,screen._aim_world_position())
	check(screen.lock_target==null and screen._aim_world_position()==enemy.position,"no background reacquire after failed handoff")
	var event=InputEventJoypadButton.new(); event.button_index=JOY_BUTTON_B; event.pressed=true
	screen.touch_mode=false
	var pad=root.get_node("Gamepad")
	var motion=InputEventJoypadMotion.new(); motion.axis=JOY_AXIS_RIGHT_Y; motion.axis_value=1.0
	pad.capture(motion); motion.axis_value=0.0; pad.capture(motion)
	screen._input(event)
	check(screen.lock_target==enemy,"Xbox B uses cursor instead of the last stick direction")
	enemy.hp=0
	screen._update_target_lock(0.11,screen._aim_world_position())
	actor.position.x+=10
	screen._update_stick_aim(1.0)
	check(screen.lock_target==null and screen._aim_world_position()==enemy.position,"gamepad setting independent and aim stays at death point")
	actor.position.x-=10
	enemy.hp=1000
	motion.axis_value=1; pad.capture(motion); screen._update_stick_aim(0.01); motion.axis_value=0; pad.capture(motion)
	check(screen._aim_world_position()!=enemy.position,"stick resumes manual aim")
	session.settings.gamepadAutoLock=true
	screen.stick_aim_offset=enemy.position-actor.position
	screen._input(event)
	enemy.position.x+=2300
	screen._update_target_lock(0.11,screen._aim_world_position())
	check(screen.lock_target==closer,"controller hands off once when target leaves range")
	enemy.position.x-=2300
	screen._toggle_lock()
	screen.stick_aim_offset=Vector2(450,0); screen.displayed_zoom=1.5
	screen._input(event)
	check(screen.lock_target==null,"gamepad lock respects the zoomed reticle radius")
	pad.reset()
	check(world.ai.in_sight(actor,enemy),"AI sees nearby target")
	enemy.position=actor.position+Vector2(1300,0)
	check(not world.ai.in_sight(actor,enemy),"AI cannot engage outside fixed view")
	screen.touch_mode=false; screen.zoom_level=0.4; screen.displayed_zoom=0.4; screen.altitude_zoom=0.8
	world.camera.zoom=Vector2.ONE*0.4*0.8/screen.view_shrink
	var before_zoom:Vector2=world.camera.zoom
	var wheel=InputEventMouseButton.new(); wheel.button_index=MOUSE_BUTTON_WHEEL_DOWN; wheel.pressed=true
	screen._input(wheel)
	check(is_equal_approx(screen.zoom_level,0.4) and world.camera.zoom==before_zoom,"zoom limit does not overwrite height-adjusted camera zoom")
	actor.configure(session.default_config("MS_06K"))
	actor.slot=actor.weapon_ids.find("ZN_MS_06K_BigGun")
	screen.touch_mode=true
	session.settings.mobileAutoLock=false
	# Look ahead to keep the guided boundary visible at the widest zoom.
	screen.scope_pan=Vector2(480,0)
	screen.displayed_zoom=0.4; screen.altitude_zoom=0.8
	enemy.position=actor.position+Vector2(2250,0)
	screen.lock_target=enemy
	screen._update_target_lock(0.11,enemy.position)
	check(screen._guided_equipped() and screen.lock_target==enemy,"guided lock holds through 2250 units")
	enemy.position.x+=1
	screen._update_target_lock(0.11,enemy.position)
	check(screen.lock_target==null,"guided lock drops beyond 2250 units")
	screen.displayed_zoom=1.0; screen.altitude_zoom=1.0
	screen.scope_pan=Vector2.ZERO
	enemy.position=actor.position+Vector2(350,0)
	screen.lock_target=enemy
	enemy.position=actor.position+Vector2(0,730)
	screen._update_target_lock(0.11,enemy.position)
	check(screen.lock_target==null and screen._aim_world_position()==actor.position+Vector2(350,0),"lost visibility keeps last visible point")
	screen.touches[44]={"zone":"aim","origin":Vector2.ZERO,"position":Vector2(50,0)}
	screen._update_stick_aim(0.016)
	screen.touches.clear()
	enemy.position=actor.position+Vector2(350,0)
	world.spatial.rebuild(world.actors)
	screen.stick_aim_offset=Vector2(486,0)
	screen._toggle_lock()
	check(screen.lock_target==enemy,"missile reticle accepts 136 pixel offset")
	screen.lock_target=null
	screen.stick_aim_offset=Vector2(488,0)
	screen._toggle_lock()
	check(screen.lock_target==null,"missile reticle rejects 138 pixel offset")
	screen.touch_mode=false
	var audio=root.get_node("GameAudio"); audio.enabled=true
	actor.configure(session.default_config("RX_75R")); actor.in_space=false; actor.velocity=Vector2(100,0)
	audio.update_engines([actor],actor.position)
	var starts:int=audio.engine_play_starts
	for i in range(10): audio.update_engines([actor],actor.position)
	check(audio.engine_play_starts==starts and starts>0,"tank movement retains one looping voice")
	audio.stop_battle(); screen.queue_free(); await process_frame; await process_frame
	print("SPACE INPUT failures=",failures); quit(failures)
