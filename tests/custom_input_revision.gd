extends SceneTree

var failures := 0
func _initialize(): call_deferred("run")

func check(ok: bool, title: String):
	print("PASS " if ok else "FAIL: ", title)
	if not ok: failures += 1

func key(code: Key, down: bool):
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func finger(pos: Vector2, down: bool):
	var event := InputEventScreenTouch.new()
	event.index = 2
	event.position = pos
	event.pressed = down
	root.push_input(event,true)

func settle():
	for i in 4: await process_frame

func run():
	var session = root.get_node("Session")
	var original := {}
	for name in ["touch","touchLayout","keyBindings","gamepadBindings","rotationLock"]: original[name] = session.settings[name]
	check(ProjectSettings.get_setting("display/window/handheld/orientation") == DisplayServer.SCREEN_LANDSCAPE, "mobile startup is landscape before settings load")
	session.settings.touch = "off"
	session.settings.touchLayout = {}
	session.settings.keyBindings = {}
	session.settings.gamepadBindings = {}
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	screen.world.set_physics_process(false)
	screen.selection_remaining = 0
	screen._deploy()
	screen.intro_remaining = 0
	screen.world.suspended = false
	screen.world.player.entry_remaining = 0
	await settle()
	screen._open_settings()
	var panel = screen.settings_overlay
	var keys = panel.bindings_panel
	panel.tabs.current_tab = keys.get_index()
	await settle()
	keys.buttons.tackle.pressed.emit()
	key(KEY_R,true)
	key(KEY_R,false)
	check(screen.keys.tackle == KEY_R and screen.keys.reload == KEY_E, "new key swaps with previous owner")
	keys.buttons.fire.pressed.emit()
	key(KEY_X,true)
	key(KEY_X,false)
	check(screen.keys.fire == KEY_X, "held action reassigned")
	keys.buttons.cycle.pressed.emit()
	var side := InputEventMouseButton.new()
	side.button_index = MOUSE_BUTTON_XBUTTON1
	side.pressed = true
	side.position = Vector2(600,310)
	root.push_input(side,true)
	check(screen.keys.cycle == -MOUSE_BUTTON_XBUTTON1, "mouse side button captured")
	side.pressed = false
	root.push_input(side,true)
	keys.buttons.up.pressed.emit()
	key(KEY_ESCAPE,true)
	key(KEY_ESCAPE,false)
	check(is_instance_valid(screen.settings_overlay) and keys.pending.is_empty() and screen.keys.up == KEY_W, "cancel capture leaves settings open")
	panel.close()
	await settle()
	side.pressed = true
	root.push_input(side,true)
	side.pressed = false
	root.push_input(side,true)
	key(KEY_R,true)
	key(KEY_X,true)
	screen._physics_process(0.016)
	var command: Dictionary = screen.world.commands[screen.world.player.actor_id]
	check(command.get("cycle_secondary",false), "side button cycles secondary")
	check(command.fire and command.tackle and not command.has("reload"), "held and single-press bindings reach combat")
	key(KEY_R,false)
	key(KEY_X,false)
	session.set_setting("touch","on")
	screen._open_settings()
	panel = screen.settings_overlay
	var mobile = panel.tabs.get_node("MobileBindings")
	var pad_panel = panel.gamepad_panel
	check(mobile.get_index() == panel.bindings_panel.get_index()+1 and pad_panel.get_index() == mobile.get_index()+1, "desktop, mobile and gamepad tabs in order")
	panel.tabs.current_tab = pad_panel.get_index()
	await settle()
	check(pad_panel.buttons.has("system") and pad_panel.buttons.has("form") and not pad_panel.buttons.has("boost_system") and not pad_panel.buttons.has("flight") and not pad_panel.buttons.has("transform"),"gamepad has one system and one form binding")
	check(pad_panel.buttons.has("recall") and screen.pad_keys.recall == JOY_BUTTON_DPAD_DOWN+1,"recall available on D-pad down")
	check(not panel.tabs.has_node("Controls/HelpScroll") and mobile.has_node("rotationLock"),"save tab omits control tutorial")
	var rotation := mobile.get_node("rotationLock") as CheckButton
	rotation.button_pressed = false
	check(session._mobile_orientation() == DisplayServer.SCREEN_SENSOR_LANDSCAPE, "unlocked and legacy preferences only allow landscape flips")
	rotation.button_pressed = true
	check(session._mobile_orientation() == DisplayServer.SCREEN_LANDSCAPE, "lock restores fixed landscape")
	var migrated = pad_panel.bindings.load_keys({"system":JOY_BUTTON_DPAD_DOWN+1,"transform":JOY_BUTTON_DPAD_LEFT+1})
	check(migrated.system==JOY_BUTTON_DPAD_DOWN+1 and migrated.form==JOY_BUTTON_DPAD_LEFT+1, "merged bindings retain custom D-pad positions")
	check(migrated.recall != migrated.system and migrated.recall != migrated.form and migrated.recall != migrated.scoreboard,"legacy bindings leave recall a free key")
	pad_panel.buttons.tackle.pressed.emit()
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_B
	button.pressed = true
	root.push_input(button,true)
	check(screen.pad_keys.tackle == JOY_BUTTON_B+1 and screen.pad_keys.lock == JOY_BUTTON_RIGHT_STICK+1, "rebind B without closing settings")
	button.pressed = false
	root.push_input(button,true)
	pad_panel.buttons.reload.pressed.emit()
	var trigger := InputEventJoypadMotion.new()
	trigger.axis = JOY_AXIS_TRIGGER_RIGHT
	trigger.axis_value = 0.9
	root.push_input(trigger,true)
	check(screen.pad_keys.reload == -2 and screen.pad_keys.fire == JOY_BUTTON_X+1, "swap trigger and button")
	trigger.axis_value = 0
	root.push_input(trigger,true)
	panel.tabs.current_tab = mobile.get_index()
	panel.tabs.get_node("MobileBindings/EditTouch").pressed.emit()
	await settle()
	var editor = panel.layout_editor
	check(editor.layout.nodes.has("Interact") and not editor.layout.bounds.Interact.intersects(editor.layout.bounds.Pilot) and not editor.layout.bounds.Interact.intersects(editor.layout.bounds.ChatToggle), "interaction button has a separate editable area")
	editor.layout.options.Interact = {"x":0.68,"y":0.28,"scale":1.2,"alpha":0.65}
	editor.layout.place("Interact")
	check(editor.layout.nodes.has("Transform") and editor.layout.nodes.has("System") and not editor.layout.nodes.has("Flight") and not editor.layout.nodes.has("BoostSystem"), "only two skill controls")
	var start: Vector2 = editor.layout.bounds.fire.get_center()
	var end: Vector2 = editor.canvas.size * Vector2(0.56,0.36)
	finger(editor.canvas.get_global_transform()*start, true)
	var drag := InputEventScreenDrag.new()
	drag.index = 2
	drag.position = editor.canvas.get_global_transform()*end
	root.push_input(drag,true)
	finger(drag.position,false)
	editor.scale_slider.value = 135
	editor.opacity_slider.value = 55
	check(editor.layout.bounds.fire.get_center().distance_to(end)<2,"drag relocates preview button")
	editor._save()
	await settle()
	panel.close()
	await settle()
	button.pressed = true
	screen._input(button)
	trigger.axis_value = 1.0
	screen._input(trigger)
	check(screen.requested_tackle and screen.requested_reload,"remapped button and trigger reach combat")
	screen.requested_reload = false
	trigger.axis_value = 0.9
	screen._input(trigger)
	check(not screen.requested_reload, "held trigger does not repeat one-shot actions")
	trigger.axis_value = 0.0
	screen._input(trigger)
	button.pressed = false
	screen._input(button)
	root.get_node("Gamepad").reset()
	screen._update_mobile_controls()
	var pad = screen.mobile_controls.get_node("fire")
	check(is_equal_approx(screen.interact_button.scale.x,1.2) and is_equal_approx(screen.interact_button.modulate.a,0.65) and screen.interact_button.get_global_rect().get_center().distance_to(screen.hud.global_position + screen.hud.size*Vector2(0.68,0.28))<2,"interaction layout changes reach combat")
	check(screen.touch_zones.fire.distance_to(end)<2 and is_equal_approx(pad.modulate.a,0.55),"saved position and opacity match HUD")
	check(is_equal_approx(screen._touch_radius("fire"),91.8),"scaled touch radius")
	finger(end+Vector2(85,0),true)
	check(screen.fire_input,"enlarged edge registers fire")
	finger(end+Vector2(85,0),false)
	check(not screen.fire_input,"release clears fire")
	var saved = JSON.parse_string(FileAccess.get_file_as_string("user://settings.json"))
	check(saved.keyBindings.fire == KEY_X and is_equal_approx(saved.touchLayout.fire.scale,1.35),"disk settings retain keys and layout")
	session.settings.keyBindings = saved.keyBindings
	session.settings.gamepadBindings = saved.gamepadBindings
	session.settings.touchLayout = saved.touchLayout
	root.size = Vector2i(2400,1080)
	await settle()
	screen._apply_settings()
	check(screen.pad_keys.reload == -2 and screen.pad_keys.tackle == JOY_BUTTON_B+1, "gamepad mappings survive JSON round trip")
	check(screen.keys.cycle == -MOUSE_BUTTON_XBUTTON1, "mouse binding survives JSON round trip")
	var relative: Vector2 = (screen.touch_zones.fire-screen.hud.global_position)/screen.hud.size
	check(relative.distance_to(Vector2(0.56,0.36))<0.002,"normalized position restored at ultrawide resolution")
	screen._open_settings()
	panel = screen.settings_overlay
	panel._edit_touch()
	await settle()
	panel.layout_editor.scale_slider.value = 75
	panel.close()
	await settle()
	check(session.settings.touchLayout.fire.scale > 1.3,"cancel discards unsaved layout")
	panel.gamepad_panel.reset.pressed.emit()
	check(screen.pad_keys.reload == JOY_BUTTON_X+1 and screen.pad_keys.fire == -2,"reset gamepad independently")
	panel.bindings_panel.reset.pressed.emit()
	check(screen.keys.tackle == KEY_E and screen.keys.fire == -MOUSE_BUTTON_LEFT,"defaults restored")
	panel.close()
	for name in original: session.set_setting(name,original[name])
	screen.queue_free()
	await settle()
	print("CUSTOM INPUT failures=",failures)
	quit(failures)
