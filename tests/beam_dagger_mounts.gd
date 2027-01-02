extends SceneTree
## Verify the actual equipped rig, including the energy mesh, in both RX-78XX kits.
const DT := 1.0/60.0
const PREFIX := "EF_BeamDagger_Double_"
var errors := 0
var world
var actor

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	if ok: return
	print("FAIL ",label)
	errors += 1

func blades() -> Array:
	var result := []
	for key in actor.visual.energy_sabers:
		var edge = actor.visual.energy_sabers[key]
		if edge.source_path.ends_with("/EF_BeamDagger.png") and edge.sprite.visible:
			result.append(edge.sprite)
	return result

func equip(slot: int):
	actor.arsenal.reset()
	actor.slot = slot
	actor.visual.weapon_slot = slot
	actor.visual.attack_clip = ""
	actor.visual.update_pose(0.2)
	actor.visual.update_pose(0.2)

func exercise_chain(kit: String) -> void:
	var slot: int = actor.weapon_ids.find(PREFIX+"AALDE")
	check(slot >= 0 and slot in actor.model.main_slots,kit+" AALDE available on the main wheel")
	if slot < 0: return
	var arsenal = actor.arsenal
	equip(actor.model.main_slots[1])
	actor.order_fire = false
	arsenal.switch_to(slot)
	for tick in 35: arsenal.step(DT)
	check(actor.slot == slot and arsenal.switch_remaining <= 0,kit+" switch to AALDE")
	var seen := []
	var frames := 0
	var pulses := []
	var bad_pose := false
	for tick in 100:
		actor.order_fire = tick % 8 == 0 and arsenal.combo < 2 and not seen.has(2)
		arsenal.step(DT)
		actor.visual.update_pose(DT)
		if arsenal.combo < 0:
			if seen.has(2): break
			continue
		if seen.is_empty() or seen[-1] != arsenal.combo: seen.append(arsenal.combo)
		if blades().size() != 2: bad_pose = true
		if arsenal.combo == 2 and actor.visual.attack_clip == "Common_Melee_Double_DaggerSpin":
			frames += 1
			if actor.visual.sweep_pulse>=0 and not pulses.has(actor.visual.sweep_pulse): pulses.append(actor.visual.sweep_pulse)
	actor.order_fire = false
	print(kit," input chain ",seen," spin frames ",frames," slot ",actor.slot)
	check(seen == [0,1,2] and frames >= 12,kit+" chained through the complete spin")
	check(pulses==[0,1,2],kit+" three distinct spin sounds "+str(pulses))
	check(not bad_pose,kit+" blade pair stays visible during combo")
	for stage in actor.weapon_data(slot).combos:
		var tail: float = stage.animationDuration - stage.hitEnd
		var finish: float = stage.sourceWindup + (stage.hitEnd-stage.hitStart+tail*stage.returnRate)*stage.playbackRate
		check(is_equal_approx(finish, actor.model.animations[stage.clip].duration),kit+" no cropped tail on "+stage.clip)

func exercise_kick(kit: String, from_slot: int, capture: bool, dest: String):
	var slot: int = actor.weapon_ids.find("GBO2_Common_Kick_A_Extended")
	check(slot in actor.model.main_slots,kit+" extended kick in weapon wheel")
	if slot<0:return
	equip(from_slot)
	var prior: String = actor.weapon_data(from_slot).id
	var visible_before := blades()
	var layers_before := []
	for name in actor.visual.sprites:
		if actor.visual.sprites[name].visible: layers_before.append(name)
	equip(slot)
	check(actor.visual.visibility_state().heldWeapon==prior,kit+" keep "+prior+" on selecting kick")
	var leg: Sprite2D = actor.visual.sprites.RightLeg
	var resting := leg.texture
	actor.order_fire = true
	for tick in 22:
		actor.arsenal.step(DT)
		actor.visual.update_pose(DT)
		actor.order_fire = false
	check(actor.visual.attack_clip=="Common_Kick_A_Extended",kit+" uses extended kick motion")
	check(leg.visible and leg.texture!=resting,kit+" right leg changes during kick")
	check(blades()==visible_before and actor.visual.visibility_state().heldWeapon==prior,kit+" retains "+prior+" while kicking")
	for name in actor.visual.sprites:
		check(actor.visual.sprites[name].visible==layers_before.has(name),kit+" kick layer "+str(name))
	if capture:
		await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.get_region(Rect2i(img.get_size()/2-Vector2i(320,320),Vector2i(640,640))).save_png(dest+"_"+kit+"_"+prior+"_kick.png")
	for tick in 50:
		actor.arsenal.step(DT)
		actor.visual.update_pose(DT)
	check(leg.texture==resting and not actor.arsenal.melee_active(),kit+" restores leg after kick")
	check(blades()==visible_before and actor.visual.visibility_state().heldWeapon==prior,kit+" retains "+prior+" after kick")

func run():
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	actor = world.player
	var args := OS.get_cmdline_user_args()
	var capture := not args.is_empty() and args[0].is_absolute_path() and DisplayServer.get_name() != "headless"
	for kit in ["kit_1","kit_3"]:
		actor.configure(session.default_config("RX_78XX",kit))
		check(actor.abilities.has_passive("pixy_melee_program"),kit+" innate melee program")
		actor.position = Vector2(1830,1500)
		actor.set_deployment_pending(false)
		actor.entry_remaining = 0
		actor.presentation_active = true
		actor.visible = true
		actor.facing = 0
		actor.visual.rotation = 0
		actor.order_aim = Vector2.RIGHT
		actor.plate.hide()
		actor.set_fog(false,1,true)
		world.camera.position = actor.position
		world.camera.zoom = Vector2.ONE*2.15
		world.camera.force_update_scroll()
		await process_frame
		# The 90 mm editor kit can split the finisher into a separate DG slot.
		# Actually equip that slot instead of forcing a hidden AALDE attack.
		var split_spin: bool = kit=="kit_3" and actor.weapon_ids.find(PREFIX+"AALDE") not in actor.model.main_slots
		if split_spin:
			for suffix in ["AALDF","DG"]:
				check(actor.weapon_ids.find(PREFIX+suffix) in actor.model.main_slots,kit+" equipped "+suffix)
		else:
			await exercise_kick(kit,actor.model.main_slots[1],capture,args[0] if capture else "")
			await exercise_kick(kit,actor.model.main_slots[0],capture,args[0] if capture else "")
			exercise_chain(kit)
		equip(actor.model.main_slots[1])
		check(blades().is_empty(),kit+" holstered daggers")
		for slot in actor.model.main_slots:
			var id: String = actor.weapon_data(slot).id
			if not id.begins_with(PREFIX): continue
			equip(slot)
			check(is_equal_approx(actor.weapon_data(slot).meleeSpeed,1.5),kit+"/"+id+" 1.5x after re-equipping")
			check(blades().size()==2,kit+"/"+id+" exactly two drawn blades: "+str(actor.visual.energy_sabers.keys()))
			print(kit," ",id," ",actor.visual.energy_sabers.keys())
			if id != PREFIX+("DG" if split_spin else "AALDE"): continue
			var w = actor.weapon_data(slot)
			check(w.combos.size()==(1 if split_spin else 3) and w.combos[-1].has("spinDegrees"),"no extra resting-pose hit")
			actor.arsenal._begin_melee(slot,w.combos.size()-1)
			var all_visible := true
			var sweep := 0.0
			var prev := Vector2.ZERO
			for frame in 60:
				await physics_frame
				actor.arsenal._step_melee(DT)
				actor.visual.update_pose(DT)
				world.blade_trails.step(DT)
				world.advance_lifetimes(world.effects,DT,world.effect_pool)
				var pair := blades()
				if pair.size()!=2: all_visible=false
				elif frame in range(9,25):
					var axis: Vector2 = pair[0].global_position-pair[1].global_position
					if not prev.is_zero_approx(): sweep+=prev.angle_to(axis)
					prev=axis
				if capture and frame in [0,9,13,16,19,23,29,34,46,58]:
					world.blade_trails.queue_redraw()
					world.combat_fx.queue_redraw()
					await process_frame
					await RenderingServer.frame_post_draw
					var img := root.get_texture().get_image()
					img.get_region(Rect2i(img.get_size()/2-Vector2i(320,320),Vector2i(640,640))).save_png(args[0]+"_%02d.png"%frame)
			check(all_visible,"both blades remain equipped")
			check(absf(sweep+TAU)<0.45,"one clockwise-screen reversed sweep: "+str(rad_to_deg(sweep)))
			print("Observed blade sweep degrees ",rad_to_deg(sweep))
			check(not actor.arsenal.melee_active(),"recovered within one second")
	world.queue_free()
	await process_frame
	print("DAGGER MOUNTS failures=",errors)
	quit(1 if errors else 0)
