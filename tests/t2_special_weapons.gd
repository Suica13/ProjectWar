extends SceneTree

var failures := 0
var hits := []
var a
var world
var beams
var source

func _initialize():
	call_deferred("run")

func check(ok, label):
	if not ok:
		print("FAIL ",label)
		failures += 1

func equip(id, weapon_id = "", kit_index=0):
	world.effects.clear()
	world.projectile_system.active.clear()
	var entry = root.get_node("Catalog").entries.filter(func(e):return e.id==id)[0]
	a.configure(root.get_node("Session").default_config(id,entry.kits[kit_index].id))
	a.set_deployment_pending(false)
	a.position = source
	a.visible = true
	a.entry_remaining = 0
	a.presentation_active = true
	a.facing = 0
	a.visual.rotation = 0
	a.order_target = source + Vector2.RIGHT*800
	a.order_aim = Vector2.RIGHT
	a.arsenal.reset()
	a.broken_parts.clear()
	var i = a.weapon_ids.find(weapon_id)
	if i in a.model.main_slots:
		a.slot = i
		a.visual.weapon_slot = i
	elif i in a.model.secondary_slots:
		a.secondary_slot = i
	a.visual.pose_valid = false
	a.visual.update_pose(0.1)
	return i

func capture(label,focus,zoom):
	if "--capture" not in OS.get_cmdline_user_args(): return
	world.camera.position = focus
	world.render_rect = Rect2(focus-Vector2(900,550),Vector2(1800,1100))
	world.combat_fx.queue_redraw()
	world.projectile_system.queue_redraw()
	world.camera.zoom = Vector2.ONE*zoom
	world.camera.force_update_scroll()
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://Tester/EditorCheck/"+label+".png")

func advance(seconds, turn = false):
	var remaining = seconds
	while remaining>0.000001:
		var dt = minf(remaining,1.0/60)
		if turn: a.motor.step(dt)
		a.visual.update_pose(dt)
		# Physics is paused in this fixture. Let the normal hit flashes decay too.
		world.advance_lifetimes(world.effects,dt,world.effect_pool)
		beams.step(dt)
		remaining -= dt

# Optional offscreen capture of the actual renderer at a fixed 30 fps.
func stream_reel(target, sweep = false):
	var index := 0
	var frames := "sweeptest/frames" if sweep else "streamframes"
	var folder := "res://Tester/EditorCheck/"+frames
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	for item in [["RX_78_4_Bst","EF_RX_78_4_HighMegaLauncher"],["MSM_10","ZN_MSM_10_HighBeamRifle"],["ApsarasIII","ZN_ApsarasIII_MegaBeamCannon"]]:
		var slot = equip(item[0],item[1])
		if sweep and a.weapon_data(slot).irradiation.turnRate<=0: continue
		target.position = source+Vector2.RIGHT*815
		target.hp = 200000
		world.spatial.rebuild(world.actors)
		a.order_target = target.position
		if sweep:
			a.facing = deg_to_rad(-12.0)
			a.visual.rotation = a.facing
			a.order_aim = Vector2.from_angle(a.facing)
			a.order_target = source+a.order_aim*815.0
			a.visual.update_pose(0.1)
		a.order_fire = true
		for i in ceili(a.weapon_data(slot).chargeSeconds*60)+2: a.arsenal.step(1.0/60)
		a.order_fire = false
		a.arsenal.step(0.02)
		a.arsenal.step(0.02)
		for frame in 120:
			if sweep and not beams.streams.is_empty():
				var age = beams.streams[0].age
				if age>0.1:
					a.order_aim = Vector2.from_angle(deg_to_rad(20.0 if age<1.0 else 0.0))
					a.order_target = source+a.order_aim*815.0
			advance(1.0/30.0,sweep)
			await capture(frames+"/%04d"%index,source+Vector2.RIGHT*(396 if sweep else 346),0.94 if sweep else 0.74)
			index += 1
		if sweep:
			var weapon = a.weapon_data(slot)
			# A sweep into open space can leave the last pulse in flight
			# beyond the end of the four-second clip.
			advance(weapon.tuning.range/weapon.tuning.speed+beams.RELEASE)
		check(beams.streams.is_empty(),item[0]+" release")
	print("T2 recorded ",index)

func check_sweep(query):
	var muzzle := Vector2(100,100)
	var down := muzzle + Vector2.DOWN*800
	var up := muzzle + Vector2.UP*800
	var speed := 15.0
	var ramp := 0.3
	var turn: Vector2 = query.stream_turn(0,muzzle,down,speed,-0.2,-0.1,2.0,0,ramp)
	check(turn==Vector2.ZERO,"warning leaves the emitter fixed")
	turn = query.stream_turn(0,muzzle,down,speed,-0.05,0.1,2.0,0,ramp)
	check(is_equal_approx(turn.y,deg_to_rad(5.0)) and is_equal_approx(turn.x,deg_to_rad(0.25)),"only live emission accelerates")
	turn = query.stream_turn(turn.x,muzzle,down,speed,0.1,0.5,2.0,turn.y,ramp)
	check(is_equal_approx(turn.y,deg_to_rad(speed)) and is_equal_approx(turn.x,deg_to_rad(5.25)),"sweep reaches its rate limit")
	var reversal: Vector2 = query.stream_turn(turn.x,muzzle,up,speed,0.5,0.6,2.0,turn.y,ramp)
	check(reversal.x>turn.x and reversal.y>0 and reversal.y<turn.y,"reverse aim brakes before changing direction")
	turn = query.stream_turn(reversal.x,muzzle,up,speed,0.6,0.9,2.0,reversal.y,ramp)
	check(turn.y<0,"sweep changes direction after braking")
	var fixed: Vector2 = query.stream_turn(0,muzzle,up,0,0,0.1,2.0,0,ramp)
	check(fixed==Vector2.ZERO,"fixed emitters never slew")
	var edge := muzzle + Vector2.from_angle(deg_to_rad(-179))*800
	turn = Vector2(deg_to_rad(179),0)
	for frame in 60:
		turn = query.stream_turn(turn.x,muzzle,edge,speed,frame/60.0,(frame+1)/60.0,2.0,turn.y,ramp)
	check(absf(angle_difference(turn.x,deg_to_rad(-179)))<0.0001 and is_zero_approx(turn.y),"shortest turn settles across the angle seam")

func run():
	preload("res://scripts/training/training_session.gd").prepare()
	world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	beams = world.projectile_system.irradiation
	check_sweep(world.projectile_system.native_query)
	a = world.player
	# Flat central training strip. The northern lane crosses raised terraces.
	source = Vector2(1830,1500)
	a.fired.connect(func(_actor,origin,dir,weapon): hits.append([origin,dir,weapon]))
	for item in [["RX_81","EF_GLine_SBR"],["RX_81","EF_HypeBazooka"],["RX_81ST","EF_GLine_SBR"],["RX_81ST","EF_HypeBazookaKai"],["RX_81LA","EF_GLine_SBR"],["RX_81LA","EF_GLine_HBR"],["RX_81FC","EF_GLine_SBR"],["RX_81AS","EF_RX_81AS_Shotgun"]]:
		var key = item[1]
		var slot = equip(item[0],key,1 if key in ["EF_HypeBazooka","EF_HypeBazookaKai","EF_GLine_HBR"] else 0)
		check(slot>=0 and a.visual.sprites[key].visible,item[0]+" "+key+" visible")
		await capture(item[0]+"_"+key,source,3.2)
	equip("RX_78_7")
	var initial = a.secondary_slot
	var seen = {}
	for i in a.model.secondary_slots.size():
		seen[a.secondary_slot] = true
		a.arsenal.cycle_secondary()
	check(seen.size()==3 and initial==a.secondary_slot,"7th secondary cycle")
	check(not a.weapon_data(initial).get("symmetricWrist",false),"7th has different wrists")
	for id in ["EF_Railgun_79_D_RG","EF_Railgun_79_D_MS","EF_BeamSaber_A"]:
		equip("RGM_79_D",id)
		var active = []
		for name in a.visual.sprites:
			if "Railgun" in name and a.visual.sprites[name].visible: active.append(name)
		check(active.size()==1 and ("NotUsing" in active[0])==(id=="EF_BeamSaber_A"),id+" "+str(active))
		await capture(id,source,3.0)
	for id in ["RX_78_4_Bst","MS_14JG","RX_78_6","RX_78_4","RX_80PR"]:
		var w = {"MS_14JG":"Common_ArmMG","RX_78_6":"Common_ArmGL"}.get(id,"Common_ArmBR_Pink")
		var i = equip(id,w)
		check(a.weapon_data(i).get("symmetricWrist",false),id+" paired")
		for hand in 2:
			world.effects.clear()
			world.projectile_system.active.clear()
			a.arsenal.reset()
			hits.clear()
			a.secondary_slot = i
			check(a.arsenal.trigger(i),id+" wrist trigger")
			for frame in 40:
				a.arsenal.step(1.0/60)
				if hits.size()>0: break
				a.visual.update_pose(1.0/60)
			check(hits.size()==1 and hits[0][0].distance_to(a.visual.muzzle_position(i,hand))<0.05 and a.visual.wrist_barrel==hand,id+" correct hand "+str(hand))
			world.projectile_system.step(0.033)
			world.advance_lifetimes(world.effects,0.03,world.effect_pool)
			await capture(id+str(hand),source,3)
			a.broken_parts["leftArm" if hand==0 else "rightArm"] = true
			a.arsenal.cancel_broken_weapons()
			a.arsenal.step(0.4)
			check(hits.size()==1,id+" interrupted burst")
		check(a.arsenal.damage_blocked(i),id+" both wrists lost")
	var mg = equip("MS_14JG","ZN_MS_14JG_BMG")
	var fx = load("res://scripts/components/beam_batch.gd")
	check(not fx.long_pulse(a.weapon_data(mg)) and fx.bolt_color(a.weapon_data(mg)).a>0,"beam MG short pulse")
	a.order_scoped = true
	check(a.arsenal.trigger(mg),"beam MG trigger")
	a.arsenal.step(0.01)
	world.projectile_system.step(0.066)
	check(world.projectiles.size()==1 and world.projectiles[0].bolt_tint.a>0,"beam MG produces bolt")
	world.advance_lifetimes(world.effects,0.045,world.effect_pool)
	await capture("beam_mg",source+Vector2.RIGHT*95,1.65)
	a.order_scoped = false
	equip("MS_09","ZN_HeatSaber_AF_A")
	a.arsenal._begin_melee(a.slot,0)
	var stage = a.arsenal.current_stage()
	for tick in range(-6,9):
		a.arsenal.combo_age = maxf(0,float(stage.hitStart)+tick/60.0)
		a.visual.update_pose(1.0/60)
		world.blade_trails.step(1.0/60)
	check(not world.blade_trails.records.is_empty(),"Dom heated blade")
	world.blade_trails.queue_redraw()
	await capture("dom_heat",source,1.7)
	world.blade_trails.records.clear()
	world.blade_trails.queue_redraw()
	for shot in world.projectile_system.active: shot.remaining = 0
	world.projectile_system.step(0.05)
	for index in [1,2]:
		var actor = world.actors[index]
		actor.configure(root.get_node("Session").default_config("RGM_79"))
		actor.set_deployment_pending(false)
		actor.entry_remaining = 0
		actor.visible = true
		actor.presentation_active = true
		actor.set_fog(false,1,true)
		actor.modulate = Color.WHITE
		actor.visual.visible = true
		actor.hp = 200000
		actor.position = source+Vector2.RIGHT*index*640
		actor.invulnerable = 0
		actor.shield_hp = 0
		actor.visual.shield_visible = false
		actor.visual.update_pose(0.01)
	world.spatial.rebuild(world.actors)
	var target = world.actors[1]
	var back = world.actors[2]
	var sweep = "--sweep-reel" in OS.get_cmdline_user_args()
	if sweep or "--stream-reel" in OS.get_cmdline_user_args():
		await stream_reel(target,sweep)
		world.queue_free()
		await process_frame
		quit(int(failures>0))
		return
	var settings = root.get_node("Session").settings
	var saved_particles = settings.particles
	world.render_rect = Rect2(source-Vector2(400,400),Vector2(1600,800))
	for id in ["RX_78_4_Bst","MSM_10","ApsarasII","ApsarasIII"]:
		settings.particles = true
		var wid = {"RX_78_4_Bst":"EF_RX_78_4_HighMegaLauncher","MSM_10":"ZN_MSM_10_HighBeamRifle"}.get(id,"ZN_"+id+"_MegaBeamCannon")
		var slot = equip(id,wid)
		var w = a.weapon_data(slot)
		check(w.has("irradiation"),id+" irradiation")
		if not w.has("irradiation"): continue
		var expected = {"RX_78_4_Bst":[81,17.5],"MSM_10":[34,0],"ApsarasII":[132,13],"ApsarasIII":[156,13]}[id]
		check(w.irradiation.width==expected[0] and w.irradiation.turnRate==expected[1],id+" stream caliber and speed")
		var hp = target.hp
		var behind = back.hp
		a.order_target = target.position
		a.order_fire = true
		a.arsenal.step(0.2)
		a.order_fire = false
		a.arsenal.step(0.05)
		check(beams.streams.is_empty(),id+" premature discharge")
		hits.clear()
		a.order_fire = true
		for i in ceili(w.chargeSeconds*60)+2:
			a.arsenal.step(1.0/60)
		check(hits.is_empty() and a.arsenal.charge >= w.chargeSeconds,id+" holds until release")
		a.order_fire = false
		a.arsenal.step(0.02)
		a.arsenal.step(0.02)
		check(beams.streams.size()==1 and hits.size()==1,id+" single emission")
		if beams.streams.is_empty(): continue
		var b = beams.streams[0]
		var rest = a.visual.pose_for("Common_Idle",0.0) if id=="MSM_10" else {}
		var focus = source+Vector2.RIGHT*289
		advance(w.irradiation.warningSeconds*0.66)
		check(not b.lit and target.hp==hp and b.count==0,id+" telegraph")
		check(b.sparks.is_empty(),id+" no energy shed before discharge")
		await capture(id+"_warning",focus,0.87)
		if id=="ApsarasII": settings.particles = false
		advance(w.irradiation.warningSeconds*0.34+0.14)
		check(b.lit and b.front>0 and b.front<=w.tuning.speed*0.15 and target.hp==hp,id+" travel time")
		# The guide ends at first contact, including half the emitter width.
		var contact_radius = sqrt(target.hit_radius_squared)+0.5*w.irradiation.width
		check(b.guide.distance_to(b.origin)>b.front and absf(b.guide.distance_to(target.position)-contact_radius)<1.0,id+" live guide reaches the expanded hit boundary before the beam")
		if id=="ApsarasII":
			check(b.sparks.is_empty(),"particle setting suppresses energy sparks")
			settings.particles = true
		await capture(id+"_flight",focus,0.87)
		var frames = 0
		while target.hp==hp and frames<65:
			advance(1.0/60)
			frames += 1
		print("T2 ",id," near ",hp-target.hp," far ",behind-back.hp," origin ",b.origin-source," impact ",b.tip-source," age ",b.age," animation ",a.visual.attack_clip)
		check(target.hp<hp and back.hp==behind,id+" first contact")
		check(b.tip.distance_to(target.position)<sqrt(target.hit_radius_squared),id+" visible hit on hull")
		check(not b.bursts.is_empty() and b.bursts[0].major,id+" first impact shock")
		advance(1.0/30)
		await capture(id+"_contact",focus,0.87)
		advance(0.20-1.0/30)
		check(b.count==3 and b.bursts.size()>=3,id+" pulse and impact cadence")
		check(not b.sparks.is_empty() and b.sparks.size()<=beams.MAX_SPARKS,id+" bounded stream sparks")
		check(b.bursts.size()>=2 and not b.bursts[1].major,id+" lighter secondary blasts")
		if id=="RX_78_4_Bst":
			check(a.visual.attack_clip=="Common_Shoot_Two_Handed_A" and a.visual.attack_time>0.5,"Bst pose active")
		if id=="MSM_10":
			check(a.visual.current_pose==rest,"Zock holds its neutral pose throughout irradiation")
		await capture(id+"_stream",focus,0.87)
		var old_angle = b.angle
		var travelling = b.pulses.back()
		var fired_axis = travelling.axis
		var launch = travelling.start
		var initial_distance = travelling.distance
		a.order_target = source+Vector2.DOWN*1000
		var last = b.sparks[b.spark_next-1] if not b.sparks.is_empty() else null
		var old_start = last.start if last != null else Vector2.ZERO
		advance(0.1)
		check(last != null and last.start==old_start,id+" released particles stay in world space")
		check(travelling.axis==fired_axis and travelling.start==launch and travelling.point.distance_to(launch+fired_axis*(initial_distance+b.speed*0.1))<0.1,id+" emitted energy keeps original direction and speed")
		if w.irradiation.turnRate>0:
			check(b.pulses.back().axis.y>fired_axis.y and b.turn_velocity>0 and b.turn_velocity<deg_to_rad(w.irradiation.turnRate),id+" new energy follows the accelerating gun")
			check((b.guide-b.origin).normalized().y>fired_axis.y,id+" guide turns ahead of the old impact")
		else:
			check(b.pulses.back().axis.is_equal_approx(fired_axis),id+" fixed emitter stays straight")
		await capture(id+"_sweep",focus,0.87)
		advance(0.4)
		var delta = absf(angle_difference(old_angle,b.angle))
		var ramp = w.irradiation.get("turnRampSeconds",0.0)
		check(absf(delta-deg_to_rad(w.irradiation.turnRate)*(0.5-ramp*0.5))<0.001,id+" slew ramp and limit")
		var after = target.hp
		if id=="MSM_10":
			check(a.visual.current_pose==rest,"Zock remains braced during a change of aim")
			a.stun_remaining = 0.2
			beams.step(0.2)
			check(b.stop<b.age and not is_finite(a.arsenal.stream_heading),id+" interruption closes emitter")
			advance(1.5)
			a.stun_remaining = 0
		else:
			advance(3.95)
			check(b.count==20 and target.hp<=after,id+" all pulses retire once")
		beams.step(0.35)
		check(beams.streams.is_empty(),id+" cleanup")
	settings.particles = saved_particles
	# Use the actual projected shield bounds, not an assumed facing or hitbox.
	var emitter = equip("MSM_10","ZN_MSM_10_HighBeamRifle")
	var beam = a.weapon_data(emitter).duplicate()
	beam.runtime_slot = emitter
	var muzzle = a.visual.muzzle_position(emitter)
	var held_hp = target.hp
	var back_hp = back.hp
	var tuned = beam.duplicate(true)
	tuned.tuning.speed = 600.0
	tuned.irradiation.width = 48.0
	tuned.irradiation.warningSeconds = 0.5
	beams.start(a,muzzle,Vector2.RIGHT,tuned)
	advance(1.1)
	check(is_equal_approx(beams.streams[0].front,360.0) and target.hp==held_hp,"configured speed")
	target.position.y += 180
	world.spatial.rebuild(world.actors)
	advance(1.7)
	check(target.hp==held_hp and back.hp<back_hp,"sidestep before arrival exposes rear target")
	advance(2.2)
	check(beams.streams.is_empty(),"delayed tail cleanup")
	target.position.y -= 180
	world.spatial.rebuild(world.actors)
	target.hp = 200000
	back_hp = back.hp
	beams.start(a,muzzle,Vector2.RIGHT,beam)
	var whole = beams.streams[0]
	advance(3.6)
	check(whole.count==20 and target.hp<200000 and back.hp==back_hp,"one full stream terminates on first hull")
	check(not is_finite(a.arsenal.stream_heading) and beams.streams.is_empty(),"end releases actor")
	# Fire down the original lane, then sweep the barrel and translate it.
	# The previous packet must still hit the first target at its old position.
	var steer = beam.duplicate(true)
	steer.irradiation.turnRate = 90.0
	steer.irradiation.warningSeconds = 0.0
	steer.irradiation.width = 32.0
	steer.tuning.speed = 1000.0
	target.hp = 200000
	a.order_target = source+Vector2.DOWN*2000
	beams.start(a,muzzle,Vector2.RIGHT,steer)
	advance(0.16)
	var swept = beams.streams[0]
	var first_pulse = swept.pulses.front()
	var original_start = first_pulse.start
	a.position.y += 55
	var back_origin = back.position
	var prior_hp = back.hp
	back.position = first_pulse.origin+Vector2.DOWN*55+Vector2.from_angle(PI/4)*640
	world.spatial.rebuild(world.actors)
	advance(0.23)
	check(first_pulse.point.distance_to(original_start+Vector2.RIGHT*390.0)<0.1 and swept.angle>0.55,"a turn cannot move the already emitted leading edge")
	check(swept.paths.front().points[-1]==first_pulse.point and swept.paths.front().points[0]==swept.origin,"visible line connects old flight to current barrel")
	check(target.hp==200000,"no hit before travelling the original lane")
	advance(0.34)
	check(target.hp<200000 and first_pulse.hit and swept.angle>0.95,"old pulse hits original target after turning away")
	var once = target.hp
	check(back.hp==prior_hp,"new lane cannot hit before travel time")
	a.stun_remaining = 0.2
	advance(3.5)
	a.stun_remaining = 0
	check(target.hp==once and beams.streams.is_empty(),"no repeat or newly steered hit after interruption")
	check(back.hp<prior_hp,"new pulse continues down second lane after firing stops")
	back.position = back_origin
	a.position = source
	a.order_target = target.position
	a.visual.update_pose(0.01)
	world.spatial.rebuild(world.actors)
	target.shield_hp = 50000
	target.visual.shield_visible = true
	target.guarding = true
	target.visual.guarding = true
	target.facing = PI
	target.visual.rotation = PI
	target.visual.update_pose(0.2)
	var hp_before = target.hp
	var shield_dir = Vector2.ZERO
	for angle in range(-8,9):
		var axis = Vector2.RIGHT.rotated(deg_to_rad(angle))
		if world.projectile_system.shield_ray(target,muzzle,muzzle+axis*900)<0.85:
			shield_dir = axis
			break
	check(not shield_dir.is_zero_approx(),"shield visible")
	if not shield_dir.is_zero_approx():
		beams.start(a,muzzle,shield_dir,beam)
		advance(1.24)
		check(target.shield_hp<50000 and target.hp==hp_before,"shield blocks stream")
		a.stun_remaining=0.2
		beams.step(0.01)
		var remaining_shield = target.shield_hp
		advance(1.65)
		check(target.shield_hp<remaining_shield and beams.streams.is_empty(),"shield absorbs the detached tail")
		a.stun_remaining=0
	world.is_authority = false
	target.shield_hp = 0
	hp_before = target.hp
	beams.start(a,muzzle,Vector2.RIGHT,beam)
	advance(1.24)
	check(beams.streams.size()==1 and beams.streams[0].contact and target.hp==hp_before,"client visual only")
	a.slot = a.model.main_slots[0]
	beams.step(0.01)
	check(not is_finite(a.arsenal.stream_heading),"switch releases heading")
	world.is_authority = true
	world.queue_free()
	await process_frame
	print("T2 special failures=",failures)
	quit(int(failures>0))
