extends SceneTree
# Contact sheet from standalone library clips. No animation or weapon registration.
const ROWS = [
	["RGM_79","Saber_Sweep",[0,8,14,20,30,48]],
	["MS_06F","Hawk_Sweep",[0,16,26,34,46,70]],
	["MS_06F","Hawk_Spin",[0,12,19,23,27,35]]
]

func _initialize():
	call_deferred("capture")

func capture():
	var session = root.get_node("Session")
	var sweep_only := "--sweep" in OS.get_cmdline_user_args()
	var rows := ROWS
	if sweep_only:
		rows = []
		for start in range(0,57,6):
			rows.append(["RGM_79","Saber_Sweep",range(start,mini(start+6,57))])
	var view = SubViewport.new()
	view.size = Vector2i(1440,240*rows.size())
	view.world_2d = World2D.new()
	view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	for row in rows.size():
		var info = rows[row]
		var model = session.model(session.default_config(info[0]))
		var slot = model.main_slots[0]
		print(info[1]," using ",model.weapons[slot].id)
		var clip = JSON.parse_string(FileAccess.get_file_as_string("res://data/library/animations/Common_Dash_%s.json" % info[1]))
		var sampler = preload("res://scripts/core/pose_sampler.gd").new(clip,13000+row)
		for j in info[2].size():
			var bg = ColorRect.new()
			bg.size = Vector2(238,238)
			bg.position = Vector2(j*240,row*240)
			bg.color = Color("2b414d")
			view.add_child(bg)
			var visual = load("res://scripts/gm_visual.gd").new()
			visual.model=model
			view.add_child(visual)
			visual.set_process(false)
			visual.weapon_slot=slot
			visual.scale=Vector2.ONE*2.3
			visual.rotation=-PI/2
			visual.position=bg.position+Vector2(119,122)
			visual.current_pose=sampler.at_frame(info[2][j])
			visual.apply_pose()
			var label = Label.new()
			label.text=info[1]+"   /   %02d" % info[2][j]
			label.position=bg.position+Vector2(6,209)
			label.modulate=Color("acd2de")
			view.add_child(label)
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	var file := "saber-sweep" if sweep_only else "dash"
	var result=view.get_texture().get_image().save_png("res://Tester/WeaponReturnAudit/"+file+".png")
	view.queue_free()
	await process_frame
	quit(result)
