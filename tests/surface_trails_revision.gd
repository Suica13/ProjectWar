extends SceneTree

func pose(batch, index):
	if DisplayServer.get_name() == "headless": return batch.stamps[index]
	return batch.multimesh.get_instance_transform_2d(index)

var failures := 0
func _initialize():
	call_deferred("run")

func check(valid: bool, label: String):
	if not valid: failures += 1
	print("PASS " if valid else "FAIL ",label)

func run():
	create_timer(80).timeout.connect(func(): quit(2))
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	session.select_map("TRAINING")
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.suspended = true
	var a = world.player
	var fx = world.environment_fx.trails
	if DisplayServer.get_name() == "headless":
		fx.ground.queue_free()
		fx.ground = load("res://tests/surface_trail_probe.gd").new(4096,11,false)
		fx.add_child(fx.ground)
	var clock := 15.0
	for id in ["Type61","RX_75","RX_75R","EF_MinigunAPC","RGM_79","MS_06F"]:
		a.configure(session.default_config(id))
		a.set_deployment_pending(false)
		a.presentation_active = true
		a.entry_remaining = 0
		a.over_water = false
		a.facing = 0
		a.position = Vector2(1200,1400)
		a.elevation = 1
		a.visual.rotation = 0
		a.visual.moving = true
		a.visual.clock = 0
		a.velocity = Vector2(90,0)
		fx.step([],0,clock,false)
		fx.snow = 1.0 if id in ["RGM_79","MS_06F"] else 0.0
		fx.rain = 0
		for i in 59:
			a.position.x += 1.5
			a.visual.update_pose(1.0/60)
			clock += 1.0/60
			fx.step([a],1.0/60,clock,true)
		var marks = fx.ground
		await process_frame
		await process_frame
		if fx.snow > 0:
			check(marks.count == 2,id+" alternating snow prints")
			var right = pose(marks,0)
			var left = pose(marks,1)
			check(right.origin.y > 1400 and left.origin.y < 1400,id+" feet on correct sides")
			a.boosting = true
			for i in 20:
				a.visual.clock += 0.05
				clock += 0.05
				fx.step([a],0.05,clock,true)
			check(marks.count == 2,"no steps while boosting")
			a.boosting = false
		elif id == "EF_MinigunAPC":
			check(marks.count == 0,"no dry tire trails")
			fx.rain = 1
			fx.step([a],0.05,clock,true)
			a.position.x += 20
			clock += 0.05
			fx.step([a],0.05,clock,true)
			check(marks.count > 0,"rain leaves tire marks")
		else:
			check(marks.count >= 10 and marks.count%2 == 0,id+" paired tread plates")
			var first = pose(marks,0)
			check(is_equal_approx(first.y.length(),a.model.unit.surfaceTrail.width*a.visual.world_scale) and is_equal_approx(first.origin.y,1400+a.model.unit.surfaceTrail.leftX*a.visual.world_scale),id+" authored width and offset")
		var count = marks.count
		a.position.x += 500
		clock += 0.06
		fx.step([a],0.06,clock,true)
		check(marks.count == count,"no teleport streak")
	a.over_water = true
	a.elevation = -9
	for i in 8:
		a.position.x += 10
		clock += 0.06
		fx.step([a],0.06,clock,true)
	check(fx.water.count == 7,"water entry resets ground sampling")
	fx.step([],2,clock+2,true)
	check(fx.water.count==0 and fx.ground.count>0,"wake expires first")
	fx.step([],12,clock+14,true)
	check(fx.ground.count==0,"marks expire across clock wrap")
	fx.step([],0,clock+14,false)
	check(fx.contacts.is_empty(),"disabled clears sampling")
	world.queue_free()
	await process_frame
	var ui = load("res://scenes/developer/developer.tscn").instantiate()
	root.add_child(ui)
	while ui.session == null or not ui.session.ready_catalog: await process_frame
	ui.session.load_unit("RX_75")
	ui.page = 0
	ui.render()
	var width = ui.middle.find_child("Trail_width",true,false)
	check(width != null and width.value == 7,"editor loads chassis profile")
	width.value = 5.7
	ui.middle.find_child("Trail_leftY",true,false).value = -2.5
	var data = ui.session.preview_model().unit.surfaceTrail
	check(data.width==5.7 and data.leftY==-2.5 and ui.preview.visual.get_node("SurfaceTrailOverlay").visible,"editor changes visible and in model")
	if OS.get_cmdline_user_args().has("--capture-trails"):
		var list = width.get_parent()
		while not list is ScrollContainer: list = list.get_parent()
		await process_frame
		await process_frame
		list.ensure_control_visible(width)
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://Tester/trail-editor.png")
	ui.page = 1
	ui.render()
	check(not ui.preview.visual.has_node("SurfaceTrailOverlay"),"preview markers isolated")
	ui.queue_free()
	await process_frame
	print("SURFACE_TRAILS failures=",failures)
	quit(1 if failures else 0)
