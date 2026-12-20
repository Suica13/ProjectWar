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
	world.spatial.rebuild(world.actors)
	screen.touch_mode=true; screen.lock_target=null; screen.displayed_zoom=0.5
	screen._layout(); screen._update_mobile_controls()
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
	var event=InputEventJoypadButton.new(); event.button_index=JOY_BUTTON_B; event.pressed=true
	screen.touch_mode=false
	var pad=root.get_node("Gamepad")
	var motion=InputEventJoypadMotion.new(); motion.axis=JOY_AXIS_RIGHT_Y; motion.axis_value=1.0
	pad.capture(motion); motion.axis_value=0.0; pad.capture(motion)
	screen._input(event)
	check(screen.lock_target==enemy,"Xbox B uses cursor instead of the last stick direction")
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
	var audio=root.get_node("GameAudio"); audio.enabled=true
	actor.configure(session.default_config("RX_75R")); actor.in_space=false; actor.velocity=Vector2(100,0)
	audio.update_engines([actor],actor.position)
	var starts:int=audio.engine_play_starts
	for i in range(10): audio.update_engines([actor],actor.position)
	check(audio.engine_play_starts==starts and starts>0,"tank movement retains one looping voice")
	audio.stop_battle(); screen.queue_free(); await process_frame; await process_frame
	print("SPACE INPUT failures=",failures); quit(failures)
