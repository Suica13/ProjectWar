extends SceneTree

var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, label: String):
	if not ok:
		print("FAIL ",label)
		failures += 1

func run():
	preload("res://scripts/training/training_session.gd").prepare()
	var session = root.get_node("Session")
	var pad = root.get_node("Gamepad")
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_physics_process(false)
	screen.set_process(false)
	var world = screen.world
	world.set_physics_process(false)
	world.suspended = false
	world.ai_enabled = false
	screen.deploying = false
	screen.deployment.hide()
	screen.intro_remaining = 0
	screen.training_panel.hide()
	var a = world.player
	for device in ["key","touch","pad"]:
		a.configure(session.default_config("RX_78_2"))
		a.set_deployment_pending(false)
		a.entry_remaining = 0
		a.broken_parts.leftArm = true
		a.parts.refresh(a)
		screen.touch_mode = device=="touch"
		match device:
			"key":
				var press := InputEventKey.new()
				press.physical_keycode=KEY_T
				press.keycode=KEY_T
				press.pressed=true
				Input.parse_input_event(press)
				Input.flush_buffered_events()
			"pad":
				pad.active=true
				pad.buttons[JOY_BUTTON_DPAD_RIGHT]=true
			"touch":
				screen._update_mobile_controls()
				var button=screen.mobile_controls.get_node("Skills/Transform")
				check(button.visible and button.caption=="脱出","touch form button")
				screen.touches[5]={"zone":"skill:form"}
				screen._update_touch()
		for i in 60:
			screen._physics_process(1.0/60.0)
			world._apply_command(a,world.commands.get(a.actor_id,{}))
			if i==0:check(a.order_transform and not a.order_system,device+" command")
			a.tick(1.0/60.0)
			if i==58:check(a.model.unit.id=="RX_78_2" and a.abilities.charge>0.95,device+" hold")
		check(a.model.unit.id=="FF_X7" and a.motor.airborne_vehicle,device+" exit")
		if device=="key":
			var release := InputEventKey.new()
			release.physical_keycode=KEY_T
			release.keycode=KEY_T
			release.pressed=false
			Input.parse_input_event(release)
			Input.flush_buffered_events()
		screen.touches.clear()
		screen._update_touch()
		pad.reset()
		world._apply_command(a,{"move":Vector2.RIGHT,"aim":Vector2.RIGHT,"fire":true})
		var start=a.position
		var initial_ammo=a.ammo.duplicate()
		for i in 60:a.tick(1.0/60.0)
		check(a.position.distance_to(start)>1 and a.elevation>15,device+" flight")
		check(a.ammo!=initial_ammo,device+" gun")
	var ai=world.actors[1]
	ai.configure(session.default_config("RX_77_2"))
	ai.set_deployment_pending(false)
	ai.entry_remaining=0
	ai.hp=ai.attributes.hp*0.20
	world.ai.under_fire(ai)
	for i in 80:
		world.elapsed+=1.0/60.0
		world.ai.think(ai)
		world._apply_command(ai,world.commands.get(ai.actor_id,{}))
		ai.tick(1.0/60.0)
	check(ai.model.unit.id=="FF_X7","AI low HP")
	print("EJECTION INPUT ",failures," failures")
	screen.queue_free()
	await process_frame
	quit(int(failures>0))
