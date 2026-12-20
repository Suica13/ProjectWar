extends SceneTree

var failures := 0

func _initialize(): call_deferred("run")

func check(ok: bool, title: String):
	print("PASS: " if ok else "FAIL: ",title)
	if not ok: failures+=1

func settle():
	for i in 5: await process_frame

func key(screen, code: Key):
	var event:=InputEventKey.new()
	event.keycode=code
	event.pressed=true
	screen._input(event)

func run():
	var session=root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size=1
	session.room.enemies=1
	var screen=load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	screen.world.set_physics_process(false)
	screen.selection_remaining=0
	screen._deploy()
	screen.world.suspended=false
	screen.intro_remaining=0
	var hud=screen.hud
	var panel=screen.battle_chat
	var tools=hud.get_node("MobileMapTools")
	var feed: VBoxContainer = hud.get_node("Feed")
	var radar: Control = hud.get_node("Radar")
	for i in 7: screen._kill_feed(screen.world.actors[1], screen.world.player)
	var history: RichTextLabel=panel.history
	var input: LineEdit=panel.entry
	session.room_messages.clear()
	for i in 18: session.post_room_message("Pilot "+str(i)+" test message")
	session.post_room_message("readable messages ".repeat(10)+"end")
	for dims in [Vector2i(1280,720),Vector2i(1600,900),Vector2i(2400,1080),Vector2i(2048,1536)]:
		root.size=dims
		await settle()
		screen.touch_mode=false
		screen._layout()
		screen._process(0.1)
		await settle()
		check(not panel.toggle.is_visible_in_tree() and not tools.get_node("Column/Return").is_visible_in_tree(),"desktop controls hidden "+str(dims))
		check(panel.visible and not panel.editing and history.get_visible_line_count()>5,"multiple passive messages")
		var bar=history.get_v_scroll_bar()
		check(bar.value+bar.page>=bar.max_value-1.0,"newest wrapped message visible")
		var bounds=panel.get_global_rect()
		check(bounds.position.y >= feed.get_global_rect().end.y + 12 and bounds.end.y<hud.get_node("Vitals").get_global_rect().position.y,"chat between feed and unit")
		check(feed.position.x > radar.position.x and feed.position.y >= radar.get_rect().end.y + 20, "feed separated from radar")
		check(feed.get_child_count() == 5 and feed.get_child(4).visible and feed.get_child(4).get_global_rect().end.y <= bounds.position.y - 12, "five whole desktop rows above chat")
		check(history.mouse_filter==Control.MOUSE_FILTER_IGNORE,"passive log passes input through")
		key(screen,KEY_ENTER)
		await settle()
		check(panel.editing and input.has_focus() and panel.get_global_rect()==bounds,"Enter focuses in-place chat")
		check(input.get_global_rect().end.y<=bounds.end.y and history.mouse_filter==Control.MOUSE_FILTER_STOP,"reader scrolls above input")
		input.text="chat test "+str(dims)
		input.text_submitted.emit(input.text)
		await settle()
		check(not panel.editing and history.text.contains("chat test "+str(dims)) and bar.value+bar.page>=bar.max_value-1.0,"enter sends and returns to latest message")
		key(screen,KEY_Z)
		check(screen.requested_emergency_return,"keyboard return shortcut")
		screen.requested_emergency_return=false
		screen.touch_mode=true
		screen._layout()
		screen._process(0.1)
		await settle()
		check(panel.toggle.is_visible_in_tree() and tools.visible,"touch chat and return visible")
		check(feed.get_child(2).visible, "touch feed retains latest rows")
		for row in feed.get_children():
			if row.visible: check(row.get_global_rect().end.y <= panel.get_global_rect().position.y - 12, "touch rows clear chat")
		var zoom=tools.get_node("Column/Zoom")
		zoom.value=0.9
		tools.get_node("Column/Plus").pressed.emit()
		check(is_equal_approx(screen.zoom_level,1.0),"zoom button")
		tools.get_node("Column/Minus").pressed.emit()
		check(is_equal_approx(screen.zoom_level,0.9),"zoom out")
		var pads=screen.mobile_controls
		check(pads.get_node("move").size.x>=200 and not pads.has_node("boost"),"large stick with no separate boost")
		var actions=["fire","secondary","guard","lock","reload","tackle"]
		for i in actions.size():
			var shape:Rect2=pads.get_node(actions[i]).get_global_rect()
			for j in i:
				var other:Rect2=pads.get_node(actions[j]).get_global_rect()
				if shape.get_center().distance_to(other.get_center())<(shape.size.x+other.size.x)*0.5:check(false,actions[i]+" overlaps "+actions[j])
		panel.toggle.pressed.emit()
		await settle()
		check(panel.editing and input.has_focus() and panel.get_global_rect().end.y<=hud.get_node("Vitals").get_global_rect().position.y,"touch chat opens above unit")
		panel.toggle.pressed.emit()
		await settle()
		check(not panel.editing and history.is_visible_in_tree(),"mobile close preserves history")
	screen.queue_free()
	await settle()
	print("BATTLE CHAT failures=",failures)
	quit(1 if failures else 0)
