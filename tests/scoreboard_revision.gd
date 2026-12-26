extends SceneTree
var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, title: String):
	print("PASS: " if ok else "FAIL: ", title)
	if not ok: failures += 1

func key(screen, pressed):
	var event := InputEventKey.new()
	event.physical_keycode = KEY_I
	event.pressed = pressed
	screen._input(event)

func pad(screen, button):
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = true
	screen._input(event)
	event.pressed = false
	screen._input(event)

func run():
	root.size=Vector2i(1280,720)
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size=14
	session.room.enemies=15
	var screen=load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	screen.deployment.hide()
	screen.deploying=false
	screen.intro_remaining=0
	var world=screen.world
	world.set_physics_process(false)
	world.suspended=false
	world.camera.position=world.player.position
	var board=screen.scoreboard
	var bindings=load("res://scripts/core/battle_bindings.gd")
	var old=bindings.DEFAULTS.duplicate()
	old.erase("scoreboard")
	old.erase("primary_wheel")
	old.cycle=KEY_TAB
	old.guard=KEY_C
	var upgraded=bindings.load_keys(old)
	check(upgraded.scoreboard==KEY_I and upgraded.primary_wheel==KEY_TAB and upgraded.cycle!=KEY_C and upgraded.guard==KEY_C,"old custom keyboard profile keeps C binding")
	var legacy = bindings.DEFAULTS.duplicate()
	legacy.erase("primary_wheel")
	legacy.scoreboard=KEY_TAB
	legacy.guard=KEY_I
	var migrated=bindings.load_keys(legacy)
	check(migrated.primary_wheel==KEY_TAB and migrated.guard==KEY_I and migrated.scoreboard!=KEY_I,"migration preserves custom I binding")
	legacy.guard=KEY_SPACE
	check(bindings.load_keys(legacy)==bindings.DEFAULTS,"previous Tab scoreboard becomes Tab wheel")
	var oldpad=load("res://scripts/core/gamepad_bindings.gd")
	var custom=oldpad.load_keys({"form":JOY_BUTTON_DPAD_LEFT+1})
	check(custom.form==JOY_BUTTON_DPAD_LEFT+1 and custom.scoreboard!=custom.form,"old gamepad keeps custom D-pad")
	for a in world.actors:
		var stats=world.stats_for(a)
		stats.kills=(a.actor_id*5)%11
		stats.deaths=(a.actor_id*3)%7
		stats.assists=(a.actor_id*7)%5
		stats.points=stats.kills*250+stats.assists*100
	check(not board.visible,"hidden on entry")
	key(screen,true)
	for i in 5: await process_frame
	check(board.visible and not screen.requested_cycle_secondary and not world.suspended,"I opens live board without cycling or pausing")
	check(board.tables[0].rows.size()==14 and board.tables[1].rows.size()==15,"two complete teams")
	check(board.tables[0].rows[0].points>=board.tables[0].rows[1].points and board.tables[0].local_id==world.player.actor_id,"rank and self highlight")
	print("HUD ", screen.hud.size, " scroll ",board.scrolls[0].size, " table ",board.tables[0].size, " max ",board.scrolls[0].get_v_scroll_bar().max_value, " offset ",board.scrolls[0].scroll_vertical)
	check(board.scrolls[0].scroll_vertical>0,"local player revealed on open")
	world.stats_for(world.player).points=6200
	board.refresh()
	check(board.tables[0].rows[0].id==world.player.actor_id,"live score updates rank")
	key(screen,false)
	check(not board.visible,"release closes")
	pad(screen,JOY_BUTTON_DPAD_LEFT)
	for i in 4: await process_frame
	check(board.visible and board.source=="pad","D-pad opens")
	pad(screen,JOY_BUTTON_RIGHT_SHOULDER)
	pad(screen,JOY_BUTTON_DPAD_DOWN)
	check(board.selected==1 and board.scrolls[1].scroll_vertical>0 and board.scrolls[0].scroll_vertical==0,"RB + down only scrolls opposing team")
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://artifacts/premiere/standings_pad.png")
	pad(screen,JOY_BUTTON_B)
	check(not board.visible and screen.lock_target==null,"pad close does not lock")
	screen.touch_mode=true
	screen._layout()
	screen._update_mobile_controls()
	var btn=screen.hud.get_node("ScoreButton")
	check(btn.visible and screen.hud.get_global_rect().encloses(btn.get_global_rect()),"mobile toggle available")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = btn.get_global_rect().get_center()
	click.pressed = true
	root.push_input(click,true)
	click.pressed = false
	root.push_input(click,true)
	for i in 5: await process_frame
	check(board.visible and board.source=="touch","touch button opens scoreboard")
	for side in 2:
		var finger := InputEventScreenTouch.new()
		finger.index = side
		finger.pressed = true
		finger.position = board.scrolls[side].get_global_rect().get_center()
		screen._input(finger)
		var drag := InputEventScreenDrag.new()
		drag.index = side
		drag.relative = Vector2(0,-64)
		screen._input(drag)
		finger.pressed = false
		screen._input(finger)
		check(board.scrolls[side].scroll_vertical==64,"touch drag scrolls team "+str(side))
	var shot=InputEventScreenTouch.new()
	shot.position=screen.touch_zones.fire
	shot.pressed=true
	screen._input(shot)
	check(not screen.fire_input,"overlay blocks shooting")
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://artifacts/premiere/standings_touch.png")
	board.hide()
	root.get_node("Gamepad").reset()
	screen.queue_free()
	await process_frame
	await process_frame
	print("SCOREBOARD failures=",failures)
	quit(failures)
