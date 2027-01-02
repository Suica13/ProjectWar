extends SceneTree
## Run with isolated user data. Optional absolute output stem after -- saves HUD previews.
var failures := 0
var screen
var session
var actor
var bot
var human

func _initialize():
	call_deferred("run")

func check(ok: bool, message: String):
	print("PASS " if ok else "FAIL ", message)
	if not ok: failures += 1

func capture(tag: String):
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or not args[0].is_absolute_path() or DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(args[0] + "_" + tag + ".png")

func run():
	session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 2
	session.settings.autoLockOnEncounter = false
	session.settings.touch = "on"
	screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	screen.deploying = false
	screen.deployment.hide()
	screen.message_panel.hide()
	screen.intro_remaining = 0
	var world = screen.world
	world.set_physics_process(false)
	world.suspended = false
	world.ai_enabled = false
	actor = world.player
	bot = world.actors[1]
	human = world.actors[2]
	actor.configure(session.default_config("RGM_79"))
	human.configure(session.default_config("RGM_79"))
	bot.configure(session.default_config("RGM_79"))
	actor.position = Vector2(4000,3000)
	actor.team = 1
	bot.team = 0
	human.team = 0
	human.owner_peer = 13
	human.network_name = "PILOT-02"
	bot.owner_peer = 0
	bot.position = actor.position + Vector2(240,50)
	human.position = actor.position + Vector2(-320,-40)
	for unit in [actor,bot,human]:
		unit.set_deployment_pending(false)
		unit.entry_remaining = 0
		unit.set_fog(false,1.0,true)
		unit.presentation_active = true
		unit.visible = true
		unit.visual.update_pose(0)
	world.spatial.rebuild(world.actors)
	world.camera.position = actor.position
	world.camera.make_current()
	screen.touch_mode = true
	screen.displayed_zoom = 1.0
	screen.altitude_zoom = 1.0
	world.camera.zoom = Vector2.ONE / screen.view_shrink
	screen._layout()
	screen._update_mobile_controls()
	screen._update_instruments(0.05)
	screen.ui_clock = 0.1
	screen._process(0.0)
	await process_frame
	await process_frame
	await test_settings()
	await physics_frame
	screen.touch_mode = true
	check(world.line_clear(actor.position,human.position) and human.owner_peer == 13, "visible human fixture")
	screen.stick_aim_offset = bot.position - actor.position
	session.settings.lockPriority = "cursor"
	session.settings.autoLockOnEncounter = false
	screen._toggle_lock()
	check(screen.lock_target == bot and not screen.human_lock, "first press prefers the reticle")
	screen._toggle_lock()
	check(screen.lock_target == human and screen.human_lock and human.plate_visible() and not bot.plate_visible(), "second press selects only the visible enemy player")
	screen._update_mobile_controls()
	check(screen.mobile_controls.get_node("lock").icon_override == "lock_player", "human lock button matches target")
	screen.Aim.refresh(screen)
	screen.hud.queue_redraw()
	await capture("human")
	await physics_frame
	screen._toggle_lock()
	check(screen.lock_target == null and not human.plate_visible(), "third press releases the target and plate")
	screen._update_mobile_controls()
	check(screen.mobile_controls.get_node("lock").icon_override == "lock", "unlock button resets")
	var old_model = human.model
	human.model = human.model.duplicate()
	human.model.cost = bot.model.cost + 100
	session.settings.lockPriority = "cost"
	screen._toggle_lock()
	check(screen.lock_target == human and not screen.human_lock, "COST searches beyond the cursor ring")
	screen._toggle_lock()
	check(screen.human_lock and screen.lock_target == human, "second stage changes even when already targeting a player")
	screen._toggle_lock()
	human.model = old_model
	human.set_fog(true,0.0,true)
	screen._toggle_lock()
	screen._toggle_lock()
	check(screen.lock_target == null, "hidden player cannot be selected")
	session.settings.autoLockOnEncounter = true
	screen._update_target_lock(0.2,actor.position)
	check(screen.lock_target == bot, "automatic lock acquires on encounter")
	screen._toggle_lock()
	screen._update_target_lock(0.2,bot.position)
	check(screen.lock_target == null, "manual release suppresses reacquisition")
	bot.set_fog(true,0.0,true)
	screen._update_target_lock(0.2,bot.position)
	bot.set_fog(false,1.0,true)
	screen._update_target_lock(0.2,bot.position)
	check(screen.lock_target == bot, "next encounter re-arms auto-lock")
	screen._update_mobile_controls()
	check(screen.mobile_controls.get_node("lock").icon_override == "lock_priority", "priority lock button matches target")
	human.set_fog(false,1.0,true)
	human.team = actor.team
	human.state_kernel.present_plate(actor.team,false)
	bot.state_kernel.present_plate(actor.team,false)
	screen.Aim.refresh(screen)
	screen.hud.queue_redraw()
	await capture("priority")
	await process_frame
	check(human._caption_friendly and actor._friendly() and not bot._caption_friendly, "red side sees friendly blue and enemy red plates")
	screen.lock_target = null
	test_sticks()
	test_wheel()
	screen.queue_free()
	await process_frame
	print("Lock and controls failures: ",failures)
	quit(1 if failures else 0)

func test_settings():
	screen._open_settings()
	screen._update_mobile_controls()
	var settings = screen.settings_overlay
	var panel = settings.tabs.get_node("Aim")
	settings.tabs.current_tab = panel.get_index()
	await process_frame
	await process_frame
	panel.get_node("Encounter").button_pressed = true
	var priority = panel.find_child("Priority",true,false)
	priority.select(1)
	priority.item_selected.emit(1)
	var mobile = panel.find_child("mobileAimSensitivity",true,false)
	var pad = panel.find_child("gamepadAimSensitivity",true,false)
	mobile.value = 150
	pad.value = 75
	var saved = JSON.parse_string(FileAccess.get_file_as_string("user://settings.json"))
	check(saved.autoLockOnEncounter and saved.lockPriority == "cost" and saved.mobileAimSensitivity == 1.5 and saved.gamepadAimSensitivity == 0.75,"settings save independently")
	check(panel.get_global_rect().encloses(pad.get_global_rect()), "sensitivity sliders fit")
	await capture("settings")
	settings.close()
	await process_frame

func test_sticks():
	var pad = root.get_node("Gamepad")
	pad.reset()
	screen.touch_mode = true
	screen.stick_aim_offset = Vector2.ZERO
	screen.touches[7] = {"zone":"aim","origin":Vector2.ZERO,"position":Vector2.RIGHT*500}
	screen._update_stick_aim(0.1)
	check(is_equal_approx(screen.stick_aim_offset.x,135.0),"touch sensitivity")
	screen.scope_pan = Vector2(240,-80)
	screen.displayed_zoom = 0.4
	var size: Vector2 = screen.get_viewport_rect().size
	for side in [Vector2(1,1),Vector2(-1,-1),Vector2(1,-1),Vector2(-1,1)]:
		screen.touches[7].position = side * 500
		screen._update_stick_aim(20)
		var pos: Vector2 = (screen._aim_world_position()-actor.position-screen.scope_pan)*0.4 + size*0.5
		check(pos.distance_to((side*size).clamp(Vector2.ZERO,size-Vector2.ONE))<0.01, "touch reaches corner "+str(side))
		var old: Vector2 = screen.stick_aim_offset
		screen.touches[7].position *= -1
		screen._update_stick_aim(0.01)
		check((old-screen.stick_aim_offset).dot(side)>0,"no overshoot on reversal")
	screen.touches.clear()
	screen.touch_mode = false
	screen.stick_aim_offset = Vector2.ZERO
	screen.scope_pan = Vector2.ZERO
	screen.displayed_zoom = 1.0
	var motion := InputEventJoypadMotion.new()
	motion.axis = JOY_AXIS_RIGHT_X
	motion.axis_value = 1
	pad.capture(motion)
	screen._update_stick_aim(0.1)
	check(is_equal_approx(screen.stick_aim_offset.x,67.5),"gamepad sensitivity")
	screen._update_stick_aim(10)
	check(is_equal_approx(screen.stick_aim_offset.x,size.x/2-1),"gamepad stops at right edge")
	pad.reset()
	check(screen.clamp_aim_screen(Vector2(-20,5000)) == Vector2(0,size.y-1),"mouse and lock projection remain on screen")

func test_wheel():
	actor.configure(session.default_config("RX_78NT_1"))
	actor.set_deployment_pending(false)
	actor.entry_remaining = 0
	screen.touch_mode = true
	screen._layout()
	screen._update_mobile_controls()
	screen._update_instruments(0.05)
	for key in ["main_wheel","sub_wheel"]:
		var touch := InputEventScreenTouch.new()
		touch.position = screen.touch_zones[key]
		touch.index = 4
		touch.pressed = true
		screen._input(touch)
		var wheel = screen.weapon_wheel
		check(wheel.visible,"wheel opens on press "+key)
		var next: int = (wheel.slots.find(wheel.original)+1)%wheel.slots.size()
		var drag := InputEventScreenDrag.new()
		drag.index = 4
		drag.position = touch.position + Vector2.UP.rotated(next*TAU/wheel.slots.size())*52
		screen._input(drag)
		check(wheel.selected == next,"short local swipe highlights sector "+key)
		touch.position = drag.position
		touch.pressed = false
		screen._input(touch)
		var chosen: int = screen.requested_slot if key == "main_wheel" else screen.requested_secondary_slot
		check(not wheel.visible and chosen == wheel.slots[next],"release selects "+key)
		screen.requested_slot = -1
		screen.requested_secondary_slot = -1
		touch.position = screen.touch_zones[key]
		touch.pressed = true
		screen._input(touch)
		screen._input(drag)
		touch.pressed = false
		screen._input(touch)
		check(not wheel.visible and screen.requested_slot == -1 and screen.requested_secondary_slot == -1, "return to button cancels swipe "+key)
