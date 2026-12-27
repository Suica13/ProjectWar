extends SceneTree
const Modes = preload("res://scripts/core/cannon_modes.gd")
var fails := 0
func _initialize(): call_deferred("run")
func check(ok, what):
	if not ok: fails += 1; print("FAIL ",what)

func show_slot(a, id):
	a.slot = a.weapon_ids.find(id)
	a.visual.weapon_slot = a.slot
	a.visual.update_pose(0.01)
	var names := []
	for key in a.visual.sprites:
		if a.visual.sprites[key].visible and ("Saber" in key or "Javelin" in key or "Rifle" in key or "BR" in key or "SHM" in key):
			names.append(key)
	print(id, " -> ", names)
	return names

func shot(label):
	if not "--weapon-shots" in OS.get_cmdline_user_args(): return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://Tester/EditorCheck/"+label+".png")

func run():
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.suspended = false
	world.ai_enabled = false
	var a = world.player
	var sys = world.projectile_system
	session.settings.particles = true
	a.configure(session.default_config("RX_78_2","kit_1"))
	var dual = show_slot(a,"EF_BeamSaber_Double_AALDF")
	check(dual.filter(func(k):return "Saber" in k).size()==2 and not str(dual).contains("Body_BeamSaber"),"both stowed hilts hidden")
	var catalog = root.get_node("Catalog")
	var v = catalog.definition("RX_78_2").variant("kit_1").duplicate(true)
	var extra = "EF_GroundTypeBeamRifle"
	var ix = v.weapons.map(func(w):return w.id).find(extra)
	check(ix>=0,"extra rifle in library")
	v.main_slots.append(ix)
	var draft=load("res://scripts/core/loadout_builder.gd").build(v,{})
	draft.animations=a.model.animations
	draft.audio=a.model.audio
	draft.presentation=a.model.presentation
	a.configure(a.config,draft)
	var first=show_slot(a,"EF_RX_78_2_BR")
	var third=show_slot(a,extra)
	check("EF_GroundTypeBeamRifle_EF_GroundTypeBeamRifle" not in first and "EF_RX_78_2_BR" in first and "EF_GroundTypeBeamRifle_EF_GroundTypeBeamRifle" in third and "EF_RX_78_2_BR" not in third,"slot 2/3 exclusive")
	a.configure(session.default_config("RX_78_2","main_2"))
	a.set_deployment_pending(false)
	a.entry_remaining=0
	a.position=Vector2(2100,1500)
	a.visible=true
	a.invulnerable=0
	a.visual.show()
	a.facing=0
	a.visual.rotation=0
	a.order_target=a.position+Vector2(320,0)
	world.camera.position=a.position+Vector2(115,0)
	world.camera.zoom=Vector2(2,2)
	world.camera.reset_smoothing()
	world.render_rect=Rect2(a.position-Vector2(500,500),Vector2(1500,1000))
	var lance = show_slot(a,"EF_BeamJavelin_BF_B")
	check(str(lance).contains("Javelin") and not str(lance).contains("EF_BeamSaber") and a.visual.energy_sabers.size()==1 and a.visual.energy_sabers.values()[0].javelin,"javelin alone")
	a.visual.update_pose(0.16)
	await shot("weapon_javelin")
	show_slot(a,"EF_SHM")
	a.arsenal.switch_remaining=0
	a.arsenal.weapon_ready[a.slot]=0
	check(a.arsenal.trigger(a.slot),"hammer trigger")
	check(not a.arsenal.channeling() and a.arsenal.action_locked(),"throw does not steer as artillery")
	a.order_aim=Vector2.RIGHT
	var turns := 0.0
	for i in 85:
		world.elapsed+=0.01
		a.motor.step(0.01)
		check(absf(a.facing)<0.01,"throw preserves aim "+str(i))
		a.arsenal.step(0.01)
		a.visual.update_pose(0.01)
		sys.step(0.01)
		var arm: Dictionary = a.visual.current_pose.get("RightArm",{})
		check(is_zero_approx(arm.get("x",0)) and is_zero_approx(arm.get("y",0)),"shoulder stays seated")
		var palm = a.visual.sprites.ArmR.to_global(Vector2(1,-10.5))
		check(palm.distance_to(a.visual.hammer.grip())<0.05,"cable anchored on palm")
		if a.visual.hammer.visible:
			check(palm.distance_to(a.visual.hammer.global_position)<0.05,"spin pivot at grip")
		if i<49: turns=maxf(turns,a.visual.hammer.phase)
		if i==27: await shot("weapon_spin")
		if i==60:
			check(sys.tethers.size()==1 and not a.visual.sprites.EF_SHM.visible,"only flying hammer")
			await shot("weapon_cast")
	check(turns>TAU*1.9,"two turns")
	for yaw in [PI/3,PI,-PI/4]:
		a.visual.rotation=yaw
		a.visual.update_pose(0.01)
		var arm: Dictionary = a.visual.current_pose.get("RightArm",{})
		check(is_zero_approx(arm.get("x",0)) and is_zero_approx(arm.get("y",0)),"shoulder stays seated")
		var palm = a.visual.sprites.ArmR.to_global(Vector2(1,-10.5))
		check(palm.distance_to(a.visual.hammer.grip())<0.05,"turning grip")
	a.visual.rotation=0
	sys.step(0.6)
	a.visual.update_pose(0.6)
	check(sys.tethers.is_empty() and a.visual.sprites.EF_SHM.visible and a.visual.sprites.EF_SHM.offset==Vector2.ZERO,"hammer returns")
	a.arsenal.switch_remaining=0
	a.visual.attack_clip=""
	a.order_fire=true
	a.visual.update_pose(0.01)
	var rest:Dictionary=a.visual.pose_for("Common_Idle",0.0)
	for i in 15:
		a.visual.update_pose(0.1)
		check(a.visual.current_pose == rest,"held input suppresses idle")
	a.order_fire=false
	a.order_aim=Vector2.UP
	a.visual.update_pose(0.1)
	a.visual.update_pose(0.99)
	check(a.visual.current_pose == rest,"aim resets one second delay")
	a.visual.update_pose(0.13)
	var live:Dictionary=a.visual.pose_for("Common_Idle",a.visual.clock)
	check(a.visual.current_pose != rest and a.visual.current_pose != live,"idle blends in")
	a.visual.update_pose(0.20)
	check(a.visual.current_pose == a.visual.pose_for("Common_Idle",a.visual.clock),"idle resumes")
	a.order_aim=Vector2.RIGHT
	a.configure(session.default_config("RX_77_2","kit_2"))
	a.position=Vector2(2100,1500)
	a.order_target=a.position+Vector2(430,0)
	a.invulnerable=0
	a.visual.rotation=0
	a.facing=0
	a.visual.update_pose(0.01)
	var w=a.weapon_data(a.weapon_ids.find("Common_DoubleCannon"))
	for gun in [w,Modes.switch(w,w)]:
		var before=sys.trails.size()
		sys.fire(a,a.visual.muzzle_position(a.weapon_ids.find(gun.id)),Vector2.RIGHT,gun)
		for frame in 10:
			world.elapsed+=0.016
			sys.step(0.016)
		check(sys.trails.size()>before,"cannon trail "+str(Modes.current(gun)))
		if Modes.current(gun)==Modes.ARC: await shot("weapon_arc")
		sys.active.clear()
		sys.step(0.6)
	world.queue_free()
	await process_frame
	print("HELD AND FLIGHT failures=",fails)
	quit(int(fails>0))
