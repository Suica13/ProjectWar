extends SceneTree

const Energy = preload("res://scripts/rendering/energy_saber.gd")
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
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	w.set_process(false)
	w.ai_enabled = false
	session.settings.particles = true
	var a = w.player
	a.configure(session.default_config("RGM_79T"))
	a.visible = true
	a.presentation_active = true
	a.set_deployment_pending(false)
	a.entry_remaining = 0
	var v = a.visual
	v.update_pose(0.1)
	var led = v.sensor_leds.get("Head")
	check(led != null and led.texture != null and led.is_visible_in_tree(), "training GM has a live camera LED")
	if led != null and led.texture != null:
		var image = led.texture.get_image()
		check(image.get_used_rect().has_area(), "nonempty lens mask")
		a.parked_by = 1
		v.update_pose(1.0)
		check(not led.is_visible_in_tree() and v.sprites.Head_Close.visible, "unoccupied visor goes dark")
		a.parked_by = -1
		v.update_pose(0.1)
		check(led.is_visible_in_tree(), "reboarding relights camera")
		v.dead = true
		v.update_pose(0.01)
		check(not led.is_visible_in_tree(), "destroyed visor goes dark")
		v.dead = false
	var config = session.default_config("RX_78_2","main_2")
	a.configure(config)
	var source = a.model.duplicate(true)
	for path in [""] + Energy.TWIN_SHEETS:
		# Use the training override to exercise the normal battle binding until
		# the double-ended weapon has an authored owner in the unit catalogue.
		var draft = source.duplicate(true)
		if not path.is_empty():
			for layer in draft.unit.layers:
				if "Javelin" in layer.name:
					draft.unit.materials.textures[layer.texture] = path
					layer.offset = {"x":12, "y":24}
					layer.rotation = -16
		a.configure(config, draft)
		a.slot = a.weapon_ids.find("EF_BeamJavelin_BF_B")
		v.weapon_slot = a.slot
		v.update_pose(0.0)
		check(v.energy_sabers.size() == 1, "one active energy weapon "+path)
		if v.energy_sabers.size() != 1: continue
		var blade = v.energy_sabers.values()[0]
		var twin = not path.is_empty()
		check((blade.reverse_strip != null) == twin and blade.javelin != twin, "sheet profile "+path)
		if twin and blade.reverse_strip == null: continue
		check(blade.shape.x == 0 and not blade.strip.visible, "starts at the grip")
		v.update_pose(0.075)
		check(is_equal_approx(blade.shape.x, 0.5), "half extension")
		v.update_pose(0.09)
		check(blade.shape.x == 1 and blade.strip.visible, "fully drawn")
		if twin:
			check(blade.reverse_strip.visible and blade.source_path == path, "second end visible")
			var back = blade.trail_curve(true)
			var tip = blade.sprite.to_local(back[0])
			var hilt = blade.sprite.to_local(back[-1])
			check(absf(hilt.y-22) < 0.01 and absf(tip.y-53) < 0.01, "lower edge anchored to hilt")
		check(blade.centers[0].y == (5 if twin else -6) and is_equal_approx(blade.centers[-1].y, -26 if twin else -33), "front anchored to original pixels")
		if twin:
			var front_tip: Vector2 = blade.sprite.to_local(blade.trail_curve()[0])
			var back_tip: Vector2 = blade.sprite.to_local(blade.trail_curve(true)[0])
			check(absf(front_tip.x+5.5) < 0.01 and absf(back_tip.x-4.5) < 0.01, "hooked tips follow both edges")
			blade.sprite.flip_h = true
			blade.sample(v.clock, false)
			check(absf(blade.sprite.to_local(blade.trail_curve()[0]).x-5.5) < 0.01 and absf(blade.sprite.to_local(blade.trail_curve(true)[0]).x+4.5) < 0.01, "mirrored hook positions")
			blade.sprite.flip_h = false
		v.rotation += 0.28
		blade.sample(v.clock + 0.02, true)
		check(absf(blade.shape.y) > 0.05, "follows swing")
		blade.sample(v.clock, false, true)
		check(blade.shape == Vector2(1,0), "interruption straightens without hiding")
		var fx = w.blade_trails
		fx.records.clear()
		a.arsenal._begin_melee(a.slot,0)
		a.arsenal.combo_age = float(a.arsenal.current_stage().hitStart)
		v.advance_animation(1.0/60)
		fx.step(1.0/60)
		check(fx.records.size() == (2 if twin else 1), "separate trails "+path+str(fx.records.keys()))
		var old_sprite = blade.sprite
		v._sync_sabers(false)
		check(old_sprite.material == null and not blade.strip.visible and (not twin or not blade.reverse_strip.visible), "pooled grip and strips reset")
		old_sprite.frame = 0
		check(not Energy.deployed(blade.source_path,old_sprite), "stowed art stays unlit")
	w.queue_free()
	await process_frame
	await process_frame
	print("POLEARM AND CAMERA ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)
