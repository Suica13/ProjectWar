extends SceneTree

var failures := 0
var origins := []

func _initialize():
	call_deferred("run")

func check(ok: bool, message: String):
	print("PASS: " if ok else "FAIL: ", message)
	if not ok: failures += 1

func count_layer(world, layer: String) -> int:
	var count := 0
	for piece in world.part_debris.pieces:
		for frame in piece.frames:
			if frame.name == layer: count += 1
	return count

func piece_for(world, layer: String) -> Dictionary:
	for piece in world.part_debris.pieces:
		for frame in piece.frames:
			if frame.name == layer: return piece
	return {}

func deploy(a):
	a.set_deployment_pending(false)
	a.entry_remaining = 0
	a.invulnerable = 0
	a.visible = true
	a.presentation_active = true
	a.facing = 0
	a.visual.rotation = 0
	a.visual.update_pose(0)

func run():
	var s = root.get_node("Session")
	s.reset_formation()
	s.create_room()
	s.room.team_size = 1
	s.room.enemies = 1
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	var world = screen.world
	world.set_physics_process(false)
	world.ai_enabled = false
	var a = world.player
	a.configure(s.default_config("RGM_79"))
	deploy(a)
	var explosions := []
	world.visual_effect.connect(func(id, point, _angle, _attachment):
		if id == "Explosion_Hit_1": explosions.append(point))
	var turns = a.motor.turns.duplicate()
	a.parts.ejection_mask = 127
	var gun = a.slot
	var speeds = a.motor.speeds.duplicate()
	var recover = a.motor.boost_recover
	check(a.parts.supported.size() == 6, "six damage locations on GM")
	check(a.parts.break_part(a, "rightArm") and not a.parts.break_part(a, "rightArm"), "arm breaks once")
	a.visual.update_pose(0)
	check(not a.visual.sprites.ArmR.visible and not a.visual.sprites.EF_90mmMG.visible, "arm and attached gun hidden")
	check(world.part_debris.pieces.size() == 1 and count_layer(world,"ArmR") == 1 and count_layer(world,"EF_90mmMG") == 1, "one grouped arm with gun detaches")
	check(a.arsenal.damage_blocked(gun) and not a.arsenal.trigger(gun), "missing arm blocks fire")
	a.die(null)
	a.explode()
	a.explode()
	check(count_layer(world,"ArmR") == 1 and count_layer(world,"ShoulderR") == 1 and count_layer(world,"EF_90mmMG") == 1 and count_layer(world,"Body") == 1, "death scatters only remaining layers once")
	world.part_debris._process(6.1)
	check(world.part_debris.pieces.is_empty(), "debris expires")
	a.restore()
	deploy(a)
	check(a.broken_parts.is_empty() and not a.arsenal.damage_blocked(gun) and a.visual.sprites.ArmR.visible, "respawn restores arm and gun")
	a.parts.ejection_mask = 127
	explosions.clear()
	check(a.parts.break_part(a,"leftArm") and a.shield_hp == 0,"left arm can detach with shield still intact")
	a.visual.update_pose(0)
	check(not a.visual.sprites.ArmL.visible and a.visual.sprites.ArmR.visible and not a.arsenal.damage_blocked(gun),"left arm loss leaves right arm usable")
	check(count_layer(world,"Shield") == 0 and count_layer(world,"ArmL") == 1 and explosions.size() == 1,"shield explodes instead of ejecting with arm")
	check(is_equal_approx(a.motor.turns[0], turns[0]*0.95) and is_equal_approx(a.motor.turns[1],turns[1]*0.95),"arm reduces normal and boost turn by five percent")
	a.restore()
	deploy(a)
	a.parts.ejection_mask = 127
	a.parts.break_part(a,"head")
	check(count_layer(world,"Head_Close") == 1 and count_layer(world,"Head") == 0 and piece_for(world,"Head_Close").frames[0].texture == a.visual.sprites.Head_Close.texture,"detached GM head uses closed visor texture")
	screen.deploying = false
	screen.spectating = false
	screen._update_view_filter()
	check(screen.damaged_sensor and a.parts.attack_factor == 1.0 and a.arsenal.damage_blocked(a.weapon_ids.find("Common_DoubleVulcan_MS")), "head loss disrupts video and blocks vulcan")
	a.submerged = true
	screen._update_view_filter()
	check(screen.damaged_sensor and screen.water_filter_active,"video damage coexists with underwater effect")
	a.submerged = false
	a.parts.break_part(a,"leftLeg")
	a.parts.break_part(a,"backpack")
	check(is_equal_approx(a.motor.speeds[0],speeds[0]*0.9) and is_equal_approx(a.motor.speeds[6],speeds[6]*0.75) and is_equal_approx(a.motor.boost_recover,recover*0.75), "leg and backpack penalties recompute independently")
	a.visual.moving = true
	a.visual.update_pose(0.15)
	var moving_pose = a.visual.current_pose
	check(a.parts.boost_pose and not a.boosting and not a.in_space and not moving_pose.is_empty() and moving_pose == a.visual.pose_for("OnMoving",a.visual.clock),"one broken leg uses actual thrust animation without forcing boost")
	a.visual.moving = false
	a.parts.break_part(a,"rightLeg")
	check(is_equal_approx(a.motor.speeds[0],speeds[0]*0.8) and is_equal_approx(a.motor.turns[0],turns[0]*0.8),"leg penalties add from base")
	a.visual.update_pose(0)
	for side in ["Left","Right"]:
		var leg = side + "Leg"
		var foot = side + "Foot"
		check(not a.visual.sprites[leg].visible and not a.visual.sprites[foot].visible and count_layer(world,leg) == 1 and count_layer(world,foot) == 1,side + " leg and foot detach")
		check(piece_for(world,leg).velocity.distance_to(piece_for(world,foot).velocity) > 45.0,side + " foot separates visibly from leg")
	a.die(null)
	a.explode()
	check(count_layer(world,"LeftLeg") == 1 and count_layer(world,"RightFoot") == 1 and count_layer(world,"Head_Close") == 1,"explosion does not repeat leg or head debris")
	a.restore()
	deploy(a)
	screen._update_view_filter()
	check(a.motor.speeds == speeds and a.motor.turns == turns and not a.parts.boost_pose and not screen.damaged_sensor, "no penalty on new life")
	a.apply_weapon_hit({"trueDamage":a.hp*0.2},a.position,null)
	check(a.broken_parts.is_empty(),"small hit below threshold")
	a.apply_weapon_hit({"trueDamage":a.hp*0.5,"partBreakModifier":0.0},a.position,null)
	check(a.broken_parts.is_empty(),"zero modifier prevents break")
	a.apply_weapon_hit({"trueDamage":a.hp*0.5},a.position,null)
	check(a.broken_parts.size() == 1,"large hit uses HP before the hit and rolls once")
	for detached in [true,false]:
		a.configure(s.default_config("MS_06F"))
		deploy(a)
		world.part_debris.clear()
		a.parts.ejection_mask = 127
		check(a.visual.sprites.Eye.visible, "live Zaku eye visible")
		if detached: a.parts.break_part(a,"head")
		a.die(null)
		a.visual.update_pose(0)
		check(not a.visual.sprites.Eye.visible and not a.visual.sprites.Head.visible and a.visual.sprites.Head_Close.visible == (not detached),"wreck shows only closed head if still attached")
		a.explode()
		check(count_layer(world,"Eye") == 0 and count_layer(world,"Head_Close") == 1 and count_layer(world,"Head") == 0,"Zaku only scatters closed head, no separate eye")
	a.configure(s.default_config("MS_07B3"))
	deploy(a)
	world.part_debris.clear()
	gun = a.weapon_ids.find("ZN_MS_07B3_Minigun")
	explosions.clear()
	a.parts.ejection_mask = 127
	a.shield_hp = 1
	a.apply_weapon_hit({"damageComponents":{"shell":1500},"partBreakModifier":0.0},a.position + Vector2.RIGHT*90,null,true)
	a.arsenal.switch_to(gun)
	var card = screen.primary_card
	card.update_weapon(a,gun,0.016)
	check(a.shield_hp == 0 and a.slot == gun and not card.unavailable and not card.disabled and not card.recovering, "broken shield leaves a usable gatling card")
	a.arsenal.switch_remaining = 0
	a.arsenal.weapon_ready[gun] = 0
	var ammo = a.ammo[gun]
	check(a.arsenal.trigger(gun), "broken shield gatling can fire")
	a.arsenal.step(0.08)
	check(a.ammo[gun] == ammo-1,"broken shield gatling spends one round")
	check(explosions.size() == 1 and world.part_debris.pieces.is_empty(),"shield hit always explodes without ejecting")
	a.parts.break_part(a,"leftArm")
	card.update_weapon(a,gun,0.016)
	check(card.unavailable and card.recovering and card.fill == 0 and not a.arsenal.trigger(gun),"destroyed arm still blocks gatling and turns card red")
	a.die(null)
	a.explode()
	check(count_layer(world,"ZN_MS_07B3_Minigun") == 0 and explosions.size() == 1,"no shield debris or second explosion on arm loss and death")
	a.configure(s.default_config("RGM_79"))
	deploy(a)
	world.part_debris.clear()
	a.parts.ejection_mask = 0
	a.parts.break_part(a,"rightArm")
	a.die(null)
	a.explode()
	check(world.part_debris.pieces.is_empty(),"non-ejected parts never return at death")
	a.restore()
	deploy(a)
	a.parts.ejection_mask = 127
	a.in_space = true
	a.parts.break_part(a,"rightArm")
	var space_arm = piece_for(world,"ArmR")
	check(is_inf(space_arm.travel) and is_inf(space_arm.spin_time) and space_arm.velocity.length() > 0 and space_arm.spin != 0,"debris drifts and spins for full lifetime in space")
	a.in_space = false
	a.configure(s.default_config("RX_79_G"))
	deploy(a)
	a.parts.break_part(a,"backpack")
	check(a.arsenal.damage_blocked(a.weapon_ids.find("Common_SingleVulcan_RX_79_G")) and not a.arsenal.damage_blocked(a.slot),"backpack loss blocks chest gun, not held gun")
	a.configure(s.default_config("RX_75"))
	deploy(a)
	gun = a.weapon_ids.find("EF_RX_75_MS")
	a.fired.connect(func(_actor, origin, _dir, _payload):origins.append(origin))
	var w = a.weapon_data(gun).duplicate()
	a.parts.break_part(a,"rightArm")
	a.visual.update_pose(0)
	a.arsenal._emit(gun,w)
	a.arsenal._emit(gun,w)
	check(origins.size() == 2 and origins[0].is_equal_approx(origins[1]), "both alternating shots use surviving arm")
	a.parts.break_part(a,"leftArm")
	a.arsenal._emit(gun,w)
	check(origins.size() == 2 and a.arsenal.damage_blocked(gun), "both arms missing blocks missiles")
	a.configure(s.default_config("MS_06J"))
	deploy(a)
	gun = a.weapon_ids.find("ZN_MS_06J_LegMS")
	turns = a.motor.turns.duplicate()
	a.parts.break_part(a,"backpack")
	a.parts.break_part(a,"rightArm")
	a.parts.break_part(a,"leftLeg")
	origins.clear()
	a.arsenal._emit(gun,a.weapon_data(gun).duplicate())
	a.arsenal._emit(gun,a.weapon_data(gun).duplicate())
	check(origins.size() == 2 and origins[0].is_equal_approx(origins[1]),"leg missiles survive backpack and arm loss and use remaining leg")
	a.parts.break_part(a,"rightLeg")
	a.parts.break_part(a,"leftArm")
	check(a.arsenal.damage_blocked(gun) and is_equal_approx(a.motor.turns[1],turns[1]*0.70),"both legs lost disables leg missiles and all four limbs reduce turn 30%")
	a.configure(s.default_config("RX_75R"))
	deploy(a)
	a.parts.break_part(a,"backpack")
	for id in ["Common_MortarDouble_RX_75R", "EF_RX_75R_Cannon"]:
		var index = a.weapon_ids.find(id)
		check(index >= 0 and a.arsenal.damage_blocked(index),"backpack disables " + id)
	var debris = world.part_debris
	debris.clear()
	a.configure(s.default_config("RX_78_3","kit_2"))
	deploy(a)
	a.parts.ejection_mask = 127
	a.slot = a.model.main_slots[0]
	a.visual.weapon_slot = a.slot
	a.visual.update_pose(0.2)
	check(a.visual.energy_sabers.size()==2,"G3 draws two energized blades")
	a.parts.break_part(a,"rightArm")
	a.die(null)
	a.explode()
	debris._process(1.0)
	var blades := 0
	for piece in debris.pieces:
		for frame in piece.frames:
			if frame.part=="head": check(not frame.has("emitter"),"closed head sensor stays dark")
			if not frame.has("replaces_art"): continue
			blades += 1
			var weapon = frame.emitter
			check(weapon.texture==frame.texture and weapon.transform.is_equal_approx(piece.motion*frame.pose),"blade travels with painted debris")
			var strip = weapon.get_child(0)
			check(strip.visible and strip.polygon.size()>0 and strip.material.get_shader_parameter("energy")==Vector2.RIGHT,"fully extended flowing blade after landing")
	check(blades==2,"one saber per arm after break and death")
	debris._process(4.0)
	for piece in debris.pieces:
		for frame in piece.frames:
			if frame.has("emitter"): check(is_equal_approx(frame.emitter.modulate.a,0.5*frame.alpha),"emission fades with debris")
	debris._process(1.1)
	await process_frame
	check(debris.get_child_count()==0,"expiry releases all luminous nodes")
	a.configure(s.default_config("RB_79"))
	deploy(a)
	a.parts.ejection_mask = 127
	a.die(null)
	a.explode()
	var body = piece_for(world,"Body")
	check(not body.is_empty() and body.frames[0].has("emitter") and body.frames[0].emitter.material==world.sensor_material,"detached Ball keeps its body LED mask at night")
	debris.clear()
	await process_frame
	check(debris.get_child_count()==0,"reset releases detached LED nodes")
	screen.queue_free()
	await process_frame
	print("PART DAMAGE failures=", failures)
	quit(int(failures > 0))
