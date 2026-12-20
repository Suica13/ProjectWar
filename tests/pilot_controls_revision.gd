extends SceneTree
func _initialize(): call_deferred("run")
func run():
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size=1
	session.room.enemies=1
	session.room.faction=false
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	screen.world.set_physics_process(false)
	var a=screen.world.player
	screen.selection_remaining=0.01
	screen._process(0.02)
	screen._process(0.02)
	screen._process(a.Entry.INTRO)
	for i in 4: await process_frame
	screen._layout()
	var w=screen.world
	w.ai_enabled=false
	w.suspended=false
	a.entry_remaining=0
	a.invulnerable=0
	var skill:=InputEventKey.new()
	skill.physical_keycode=KEY_F
	skill.pressed=true
	Input.parse_input_event(skill)
	Input.flush_buffered_events()
	screen._physics_process(0.016)
	w._physics_process(0.016)
	if not a.order_system or screen.interact_requested:push_error("F did not hold system skill");quit(1);return
	skill.pressed=false
	Input.parse_input_event(skill.duplicate())
	Input.flush_buffered_events()
	screen.touch_mode=true
	screen._layout()
	screen._update_instruments(0.02)
	await process_frame
	var touch := InputEventScreenTouch.new()
	touch.index=0
	touch.position=screen.pilot_button.get_global_rect().get_center()
	touch.pressed=true
	screen._input(touch)
	screen._physics_process(0.2)
	w._physics_process(0.016)
	touch.pressed=false
	screen._input(touch)
	screen._physics_process(0.4)
	w._physics_process(0.016)
	if a.on_foot():push_error("short press unexpectedly exited");quit(1);return
	touch.pressed=true
	screen._input(touch)
	screen._physics_process(0.51)
	w._physics_process(0.016)
	touch.pressed=false
	screen._input(touch)
	screen._update_instruments(0.02)
	if not a.on_foot() or screen.pilot_button.caption!="登机":push_error("hold did not exit");quit(1);return
	for i in 32:w._physics_process(1.0/60.0)
	touch.position=screen.pilot_button.get_global_rect().get_center()
	touch.pressed=true
	screen._input(touch)
	touch.pressed=false
	screen._input(touch)
	screen._physics_process(0.01)
	w._physics_process(0.016)
	if a.on_foot():push_error("mobile board failed");quit(1);return
	for i in 110: w._physics_process(1.0/60.0)
	var pad := InputEventJoypadButton.new()
	pad.button_index=JOY_BUTTON_A
	pad.pressed=true
	w.elapsed+=1
	screen._input(pad)
	screen._physics_process(0.6)
	w._physics_process(0.016)
	pad.pressed=false
	screen._input(pad)
	if not a.on_foot():push_error("pad hold failed");quit(1);return
	var key := InputEventKey.new()
	key.physical_keycode=KEY_V
	for i in 32:w._physics_process(1.0/60.0)
	for duration in [0.6,0.05]:
		key.pressed=true
		screen._input(key)
		screen._physics_process(duration)
		w._physics_process(0.016)
		key.pressed=false
		screen._input(key)
		screen._physics_process(0.016)
		w._physics_process(0.016)
		if a.on_foot() != (duration>0.5):push_error("V tap/hold board failed");quit(1);return
	for i in 110: w._physics_process(1.0/60.0)
	key.pressed=true
	screen._input(key)
	screen._physics_process(0.51)
	w._physics_process(0.016)
	key.pressed=false
	screen._input(key)
	if not a.on_foot():push_error("V hold exit failed");quit(1);return
	print("PILOT CONTROLS short press, mobile exit and board, gamepad and V tap/hold OK")
	quit()
