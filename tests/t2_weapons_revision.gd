extends SceneTree

var failures := 0
var checks := 0
var guns := 0
var launchers := 0
var swings := 0
var grenades := 0
var emitted := []
var captured := {}

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func capture(world, a, label):
	if not "--capture" in OS.get_cmdline_user_args() or captured.has(label): return
	captured[label] = true
	world.camera.position = a.position
	world.camera.zoom = Vector2.ONE * 3.25
	world.camera.force_update_scroll()
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://Tester/EditorCheck/mount_"+label+".png")

func equip(a, slot):
	a.arsenal.reset()
	a.order_scoped = false
	a.visual.attack_clip = ""
	a.slot = slot
	a.visual.weapon_slot = slot
	a.visual.pose_valid = false
	a.visual.update_pose(0.12)

func verify_tubes(a, slot: int, label: String, world):
	var w = a.weapon_data(slot)
	var v = a.visual
	var twin = w.get("individualTubes",false)
	var size = 2 if twin else 1
	launchers += 1
	check(a.capacity(slot)==size, label+" capacity")
	for rounds in range(size,-1,-1):
		a.ammo[slot] = rounds
		v.update_pose(0.02)
		var count := 0
		for spec in v.render_layers:
			if spec.get("ammoWeapon") != w.id or not v.sprites[spec.name].visible: continue
			count += 1
			var full = rounds >= (2 if twin and not spec.name.ends_with("_L") else 1)
			check(not "NotUsing" in spec.name and spec.get("ammoState","loaded")==("loaded" if full else "empty"), label+" state "+str(rounds)+" "+spec.name)
		check(count == size,label+" visible tubes "+str(rounds)+" got "+str(count))
		if twin: await capture(world,a,"tubes"+str(rounds))
	for other in a.model.main_slots:
		if other == slot: continue
		a.slot = other
		v.weapon_slot = other
		v.update_pose(0.02)
		for spec in v.render_layers:
			if spec.get("ammoWeapon") == w.id and v.sprites[spec.name].visible:
				check("NotUsing" in spec.name and spec.ammoState=="empty", label+" stowed "+spec.name)
		break
	equip(a,slot)
	a.ammo[slot]=size
	v.update_pose(0.02)
	var mounts = w.muzzle.get("mounts",[w.muzzle])
	check(v.sprites[v.muzzle_layer(w,mounts[0])].visible,label+" reload")
	emitted.clear()
	check(a.arsenal.trigger(slot),label+" fire")
	var previous := 0.0
	for i in size:
		var due = a.arsenal.plans[slot].offsets[i] + 0.005
		v.update_pose(due-previous)
		var mount = mounts[i]
		var tube = v.sprites[v.muzzle_layer(w,mount)]
		var expected = v.combat_transform()*tube.transform*Vector2(mount.point.x,mount.point.y)+Vector2(0,a.elevation)
		a.arsenal.step(due-previous)
		previous = due
		v.update_pose(0)
		check(emitted.size()==i+1 and a.ammo[slot]==size-i-1,label+" fired tube "+str(i))
		if emitted.size()>i:
			check(emitted[i][1].distance_to(expected)<0.5,label+" origin "+str(i)+" expected "+str(expected)+" got "+str(emitted[i][1]))
		check(not tube.visible,label+" spent tube "+str(i))

func run():
	var Batch = load("res://scripts/components/beam_batch.gd")
	var s = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	s.settings.particles = true
	var a = world.player
	for connection in a.fired.get_connections():
		a.fired.disconnect(connection.callable)
	a.fired.connect(func(_a,o,_dir,w): emitted.append([w.id,o]))
	for e in root.get_node("Catalog").entries:
		if not e.has("tags") or e.get("vehicle")=="ship": continue
		if not ("0079T2" in e.tags or "0083" in e.tags) or e.id in ["RX_78NT_1","RX_80PR_2","MS_06FZ"]: continue
		for kit in e.kits:
			a.configure(s.default_config(e.id, kit.id))
			a.set_deployment_pending(false)
			a.entry_remaining = 0
			a.presentation_active = true
			a.visible = true
			a.invulnerable = 0
			a.facing = 0
			a.order_aim = Vector2.RIGHT
			a.order_target = a.position + Vector2.RIGHT*1250
			var v = a.visual
			for slot in a.model.main_slots + a.model.secondary_slots:
				var w = a.weapon_data(slot)
				var label = e.id+"/"+kit.id+" "+w.id
				if w.type=="melee" and ("Heat" in w.id or w.has("heatEdge")):
					equip(a,slot)
					for i in w.combos.size():
						a.arsenal._begin_melee(slot,i)
						var stage = a.arsenal.current_stage()
						if "Kick" in str(stage.clip): continue
						world.blade_trails.records.clear()
						var moved := false
						for tick in range(-6, ceili(float(stage.hitEnd-stage.hitStart)*60)+1):
							a.arsenal.combo_age = maxf(0,float(stage.hitStart)+tick/60.0)
							v.update_pose(1.0/60)
							world.blade_trails.step(1.0/60)
							for strip in world.blade_trails.records.values():
								if strip.samples.size()>=2: moved = true
							if tick==9 and w.id in ["ZN_HeatHawk_F","ZN_HeatSaber_AF_A","ZN_HeatSword_BF"]:
								world.blade_trails.queue_redraw()
								await capture(world,a,w.id)
						swings += 1
						check(moved,label+" stationary trail "+str(i))
						for key in world.blade_trails.records:
							check("Heat" in str(key) or "EF_HSP" in str(key),label+" unrelated trail "+str(key))
					a.arsenal.combo = -1
				if not w.get("calibratedMuzzle",false): continue
				guns += 1
				if slot in a.model.main_slots: equip(a,slot)
				else:
					a.arsenal.reset()
					a.secondary_slot = slot
					v.update_pose(0.1)
				var mounts = w.muzzle.get("mounts",[w.muzzle])
				if mounts[0].layer.ends_with("_Attack"):
					var idle = v.sprites[w.id+"_Idle"]
					var attack = v.sprites[w.id+"_Attack"]
					check(idle.visible and not attack.visible,label+" resting")
					a.order_scoped=true
					v.update_pose(0.02)
					check(not idle.visible and attack.visible,label+" aiming")
					a.order_scoped=false
					check(a.arsenal.trigger(slot),label+" unscoped fire")
					v.update_pose(0.02)
					check(not idle.visible and attack.visible,label+" firing")
				if w.id.begins_with("EF_RX_78GP02A_"):
					for name in ["EF_RX_78GP02A_BeamBazooka","EF_RX_78GP02A_Bombing_Nuke"]:
						check(v.sprites[name].visible==(w.id==name),label+" conflicting launcher "+name)
				if w.id=="EF_RX_78_4_HighMegaLauncher":
					check(not v.sprites.Body_HighMegaLauncher.visible,label+" carried and stowed")
					await capture(world,a,"launcher")
				if w.id in ["ZN_MSM_07_BG","EF_RX_78_NT_1_ArmMG","ZN_YMS_15_ShieldMS","EF_RGM_79HC_ShieldMG"]:
					await capture(world,a,w.id)
				for i in mounts.size():
					var m = mounts[i]
					var muzzle = v.muzzle_position(slot,i)
					var sprite = v.sprites.get(m.layer)
					check(sprite != null and sprite.visible, label+" hidden "+m.layer)
					if sprite==null: continue
					var tip = v.combat_transform()*sprite.transform*Vector2(m.point.x,m.point.y)+Vector2(0,a.elevation)
					check(tip.distance_to(muzzle)<0.1,label+" muzzle")
					check(Batch.muzzle_tip(muzzle,0,w.id,w.category,true)==muzzle,label+" double advance")
					var stored = v.sprites.get(m.layer.trim_suffix("_Attack")+"_NotUsing")
					check(not stored or not stored.visible,label+" overlapping stowed art")
					if m.has("submergedLayer"):
						a.submerged = true
						v.update_pose(0.05)
						check(not sprite.visible and v.sprites[m.submergedLayer].visible and v.muzzle_layer(w,m)==m.submergedLayer,label+" water")
						a.submerged = false
						v.update_pose(0.05)
				if "Panzerfaust" in w.id: await verify_tubes(a,slot,label,world)
				if w.id.ends_with("_GL") and w.id.trim_suffix("_GL") in a.weapon_ids:
					grenades += 1
					var parent = a.weapon_ids.find(w.id.trim_suffix("_GL"))
					check(parent>=0 and a.capacity(slot)==1 and w.explosionRadius>0,label+" grenade")
					var before = a.ammo[parent]
					emitted.clear()
					check(a.arsenal.trigger(slot),label+" trigger")
					a.arsenal.step(0.02)
					check(emitted.size()==1 and emitted[0][0]==w.id and a.ammo[parent]==before and a.ammo[slot]==0,label+" independent grenade")
					if e.id=="RGM_79D": await capture(world,a,"grenade")
	print("T2 mounts ",guns," launchers ",launchers," swings ",swings," grenades ",grenades," checks ",checks," failures ",failures)
	check(guns>250 and launchers>=12 and swings>20 and grenades>=4,"coverage")
	world.queue_free()
	await process_frame
	await process_frame
	quit(1 if failures else 0)
