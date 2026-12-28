extends SceneTree

const Energy = preload("res://scripts/rendering/energy_saber.gd")
const SAMPLES := {
	"RGM_79FP":"EF_BeamLancer_BF_B",
	"RX_81FC":"EF_BeamLancer_Double_DF",
	"MS_15B":"ZN_MS_15B_BeamLance_BF_B",
	"MS_15A":"ZN_YMS_15_BeamSaber_B2",
	"YMS_15E":"ZN_YMS_15E_Lance_BF_B",
	"MS_14A":"ZN_TwinBeamSword_AF",
	"RGM_79SC":"Common_ArmBeamSaber_AF",
	"RGM_79HC":"EF_BeamDagger_BF_B",
	"FA_78NT_1":"EF_BeamSaber",
	"RAG_79":"EF_BeamPickaxe_B",
	"RX_78GP03D":"Common_ArmBeamSaber_XL_F_GP_03D",
	"RX_78GP02A":"EF_BeamSaber_AF_Large_Green_A",
	"FA_78_1B":"EF_BeamSaber_F_FA_78_1B",
}
var failures := 0
var checks := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func run():
	var master = Energy.source_texture(Energy.PINK).get_image()
	if master.is_compressed(): master.decompress()
	master.convert(Image.FORMAT_RGBA8)
	var arm = Energy.source_texture(Energy.ARM).get_image()
	var beam = Rect2i(20,0,20,47)
	check(master.get_region(beam).get_data() == arm.get_region(beam).get_data(), "arm reuses replacement saber")
	check(not arm.get_region(Rect2i(20,47,20,23)).get_used_rect().has_area(), "no arm grip")
	check(not arm.get_region(Rect2i(0,0,20,70)).get_used_rect().has_area(), "no stowed grip")
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	session.settings.particles = true
	var a = world.player
	for id in SAMPLES:
		a.configure(session.default_config(id))
		a.set_deployment_pending(false)
		a.entry_remaining = 0
		a.presentation_active = true
		a.visible = true
		a.invulnerable = 0
		var v = a.visual
		a.slot = a.weapon_ids.find(SAMPLES[id])
		check(a.slot >= 0, id+" equipped")
		if a.slot < 0: continue
		v.weapon_slot = a.slot
		v.update_pose(0)
		v.update_pose(0.2)
		for stage in (2 if id in ["RGM_79FP", "RGM_79SC", "MS_14A"] else 1):
			a.arsenal._begin_melee(a.slot, stage)
			a.arsenal.combo_age = float(a.arsenal.current_stage().hitStart)
			v.advance_animation(1.0/60)
			v.update_pose(0.016)
			if stage == 1:
				check(v.energy_sabers.size()==1 and v.energy_sabers.values()[0].shape.x==1, "fork stays on during stance change")
			v.update_pose(0.16)
			var msg = id+" strike "+str(stage)
			print(msg," ",v.energy_sabers.keys())
			check(not v.energy_sabers.is_empty(), msg+" lit")
			world.blade_trails.records.clear()
			world.blade_trails.step(1.0/60)
			var expected := 0
			for blade in v.energy_sabers.values():
				expected += 2 if blade.reverse_strip != null else 1
				check(blade.strip.is_visible_in_tree() and blade.shape.x == 1, msg+" extended")
				check(blade.trail_curve()[0].distance_to(blade.trail_curve()[-1])>3, msg+" blade length")
				if id in ["RX_81FC","RGM_79FP"]:
					check(blade.reverse_strip != null and blade.reverse_strip.visible, msg+" twin")
					check(blade.trail_curve()[0].distance_to(blade.trail_curve(true)[0])>2,msg+" two tips")
				if id == "RGM_79FP":
					check(blade.source_path.ends_with(["ModeA.png","ModeB.png"][stage]),msg+" stage art")
			check(world.blade_trails.records.size()==expected, msg+" distinct trails "+str(world.blade_trails.records.keys()))
			if "--capture" in OS.get_cmdline_user_args():
				world.camera.position = a.position
				world.camera.zoom = Vector2.ONE*(0.75 if id == "RX_78GP03D" else 2.35)
				world.camera.force_update_scroll()
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("res://Tester/EditorCheck/edge_"+id+str(stage)+".png")
		a.arsenal.combo = -1
		for i in a.weapon_ids.size():
			if a.arsenal.weapon(i).get("combos",[]).is_empty():
				a.slot = i
				v.weapon_slot = i
				v.update_pose(0.2)
				check(v.energy_sabers.is_empty(), id+" holstered")
				break
	world.queue_free()
	await process_frame
	await process_frame
	print("T2 energy ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)
