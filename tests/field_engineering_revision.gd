extends SceneTree
var failures := 0
func check(ok:bool,message:String):
	print("PASS " if ok else "FAIL ",message)
	if not ok: failures += 1
func _initialize(): call_deferred("run")
func run():
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var screen=load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_physics_process(false)
	screen.set_process(false)
	var w=screen.world
	w.set_physics_process(false)
	w.suspended=false
	w.ai_enabled=false
	screen.deploying=false
	screen.deployment.hide()
	screen.intro_remaining=0
	screen.touch_mode=false
	screen.training_panel.hide()
	var a=w.player
	var eng=w.engineering
	var hud=screen.builder
	for id in ["RGM_79T","MS_06T"]:
		screen.training_panel.switch_player(session.default_config(id))
		check(a.model.unit.combatRole=="support" and a.role_badge.role=="support","support role and battle badge "+id)
		check(a.model.main_slots.size()==3 and a.weapon_data(2).id==eng.TOOL,"fixed third slot "+id)
		check(a.weapon_data(2).damageComponents=={"melee":5000.0,"meleeShell":5000.0},"CQB damage")
		check(a.ammo[2]==1000 and a.capacity(2)==1000 and a.arsenal.reserves[2]==0,"tool resources "+id)
		if id=="RGM_79T":
			check(a.shield_hp==0 and a.model.shield_id.is_empty() and not a.visual.sprites.has("Shield"),"training GM shield removed")
			a.visual.weapon_slot=0
			a.visual.update_pose(0)
			check(not a.visual.sprites.Body_BeamSaberL.visible,"drawn saber removed from pack")
			a.visual.weapon_slot=1
			a.visual.update_pose(0)
			check(a.visual.sprites.Body_BeamSaberL.visible,"rifle restores pack saber")
		a.switch_weapon(2)
		a.arsenal.switch_remaining=0
		a.arsenal.weapon_ready[2]=0
		a.tick(0.016)
		a.visual.update_pose(0.1)
		check(a.visual.sprites.has(eng.TOOL) and a.visual.sprites[eng.TOOL].visible and not a.visual.sprites[eng.TOOL].flip_h,"inward wrench visible")
		if id=="RGM_79T": check(a.visual.sprites.Body_BeamSaberL.visible,"tool restores pack saber")
		var tool=a.visual.sprites[eng.TOOL]
		var arm=a.visual.sprites.ArmR
		# Fist centers in each 32px ArmR sprite, relative to its center.
		var palm := Vector2(0.5,-10.5) if id=="RGM_79T" else Vector2(5,-12.5)
		var idle_left:Transform2D = a.visual.sprites.ArmL.transform
		for phase in [-1.0,0.38,0.64,1.38,1.64]:
			a.tool_motion=phase
			a.visual.update_pose(0.01)
			if phase>=0: check(absf(angle_difference(idle_left.get_rotation(),a.visual.sprites.ArmL.rotation))>0.09,"left arm braces on both strokes "+id)
			var relative:Transform2D=arm.transform.affine_inverse()*tool.transform
			var grip := relative*Vector2(3.5,4)
			var jaw := relative*Vector2(-7,-5)
			check(grip.distance_to(palm)<0.35 and jaw.x<grip.x,"inward handle centered on palm %s %s" % [id,phase])
		var peak_turn:=0.0
		var largest_gap:=0.0
		var chest_travel:=0.0
		var chest_turn:=0.0
		var arm_min:=INF
		var arm_max:=-INF
		var sprites=a.visual.sprites
		for frame in 133:
			var previous:float=tool.rotation
			a.tool_motion=fposmod(frame/33.0,2.0)
			a.visual.advance_animation(1.0/60)
			a.visual.submit_work_pose()
			largest_gap=maxf(largest_gap,sprites.ArmR.position.distance_to(sprites.ShoulderR.position))
			largest_gap=maxf(largest_gap,sprites.ArmL.position.distance_to(sprites.ShoulderL.position))
			chest_travel=maxf(chest_travel,sprites.Body.position.length())
			chest_turn=maxf(chest_turn,absf(sprites.Body.rotation_degrees-90))
			arm_min=minf(arm_min,arm.rotation_degrees)
			arm_max=maxf(arm_max,arm.rotation_degrees)
			if frame>0: peak_turn=maxf(peak_turn,absf(angle_difference(previous,tool.rotation)))
		check(largest_gap<0.01,"shoulder shells stay on arm pivots "+id)
		check(chest_travel<0.4 and chest_turn<2.0 and arm_max-arm_min>45.0,"work stroke comes from arm, not chest "+id)
		check(rad_to_deg(peak_turn)<5.5,"stroke and loop boundaries stay smooth "+id)
		a.tool_motion=1.64
		a.visual.submit_work_pose()
		var displaced:float=tool.rotation
		a.visual.clock+=0.7
		a.visual.update_pose(0)
		check(is_equal_approx(displaced,tool.rotation),"idle clock cannot disturb a fixed work phase "+id)
		a.tool_motion=-1.0
		a.visual.update_pose(0.01)
		check(absf(angle_difference(displaced,tool.rotation))<0.04,"no snap on release "+id)
		a.visual.update_pose(0.15)
		check(a.visual.last_work_pose.is_empty(),"return to normal animation "+id)
		check(a.visual.sprites.ArmR.z_index<tool.z_index and tool.z_index<a.visual.sprites.ShoulderR.z_index and tool.scale.x<0.9,"wrench over hand, below shoulder and reduced scale")
		check(session.model(session.default_config(id,"bazooka")).main_slots.size()==3,"legacy kit fallback")
	a.set_deployment_pending(false)
	a.entry_remaining=0
	a.position=Vector2(2100,1500)
	a.facing=0
	a.visual.rotation=0
	w.camera.position=a.position
	w.spatial.rebuild(w.actors)
	await process_frame
	await process_frame
	hud.refresh()
	var wheel=screen.weapon_wheel
	var hot=InputEventKey.new()
	hot.keycode=KEY_TAB
	hot.pressed=true
	screen._input(hot)
	check(wheel.visible and wheel.modulate.a>0 and wheel.modulate.a<1,"Tab immediately opens translucent wheel")
	hot.pressed=false
	screen._input(hot)
	check(not wheel.visible and screen.requested_slot<0,"tap Tab with no selection keeps the current weapon")
	hot.pressed=true
	screen._input(hot)
	wheel.advance(0.04)
	var mid:float=wheel.modulate.a
	hot.echo=true
	screen._input(hot)
	check(wheel.modulate.a==mid,"key repeat does not restart fade")
	hot.echo=false
	wheel.advance(0.06)
	check(wheel.visible and mid>0.2 and mid<1 and wheel.modulate.a==1,"wheel fade completes")
	if "--wheel-shot" in OS.get_cmdline_user_args():
		wheel.point(Vector2.UP,0.1)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://Tester/WheelCheck/wheel.png")
	var escape:=InputEventKey.new()
	escape.keycode=KEY_ESCAPE
	escape.pressed=true
	screen._input(escape)
	hot.echo=true
	screen._input(hot)
	check(not wheel.visible and screen.requested_slot<0,"cancel during Tab hold suppresses echo")
	hot.echo=false
	hot.pressed=false
	screen._input(hot)
	hot.pressed=true
	screen._input(hot)
	screen.scope_pan=Vector2(120,40)
	for i in 30: screen._update_aim_pan(1.0/60)
	check(screen.scope_pan==Vector2(120,40),"wheel holds the original pan")
	var number=InputEventKey.new()
	number.physical_keycode=KEY_4
	number.pressed=true
	screen._input(number)
	check(wheel.visible and screen.requested_slot<0,"empty slot does not change weapon")
	number.physical_keycode=KEY_2
	screen._input(number)
	check(not wheel.visible and screen.requested_slot==a.model.main_slots[1],"number selects primary before Tab release")
	hot.pressed=false
	screen._input(hot)
	check(screen.requested_slot==a.model.main_slots[1],"Tab release does not select a second time")
	screen.requested_slot=-1
	hot.pressed=true
	screen._input(hot)
	wheel.advance(0.25)
	var motion=InputEventMouseMotion.new()
	motion.position=wheel.global_position+wheel.size/2+Vector2.UP*95
	screen._input(motion)
	hot.pressed=false
	screen._input(hot)
	check(screen.requested_slot==0 and not wheel.visible,"release selects highlighted weapon")
	screen.requested_slot=-1
	var y=InputEventJoypadButton.new()
	y.button_index=JOY_BUTTON_Y
	y.pressed=true
	screen._input(y)
	y.pressed=false
	screen._input(y)
	check(screen.requested_slot==0,"short Y cycles")
	screen.requested_slot=-1
	y.pressed=true
	screen._input(y)
	wheel.advance(0.4)
	var axis=InputEventJoypadMotion.new()
	axis.axis=JOY_AXIS_RIGHT_X
	axis.axis_value=1.0
	screen._input(axis)
	y.pressed=false
	screen._input(y)
	check(screen.requested_slot==1,"hold Y and right stick switches")
	screen.requested_slot=-1
	var b=InputEventKey.new()
	b.keycode=KEY_B
	b.pressed=true
	screen._input(b)
	check(hud.wheel,"B opens wheel")
	screen._update_aim_pan(0.1)
	check(screen.scope_pan==Vector2(120,40),"build wheel keeps the original pan")
	screen.scope_pan=Vector2.ZERO
	var click=InputEventMouseButton.new()
	click.position=hud.global_position+hud.size/2-Vector2(90,0)
	click.button_index=MOUSE_BUTTON_LEFT
	click.pressed=true
	screen._input(click)
	check(hud.blueprint=="mg_a" and eng.sites.is_empty(),"left sector previews only")
	click.button_index=MOUSE_BUTTON_RIGHT
	screen._input(click)
	check(not hud.modal() and hud.pending.is_empty(),"right click cancels")
	var pad=InputEventJoypadButton.new()
	pad.pressed=true
	pad.button_index=JOY_BUTTON_DPAD_RIGHT
	screen._input(pad)
	var stick=InputEventJoypadMotion.new()
	stick.axis=JOY_AXIS_RIGHT_X
	stick.axis_value=1.0
	screen._input(stick)
	pad.button_index=JOY_BUTTON_A
	screen._input(pad)
	check(hud.blueprint=="radar","controller selects radar")
	pad.button_index=JOY_BUTTON_B
	screen._input(pad)
	check(not hud.modal(),"controller cancels")
	screen.touch_mode=true
	var tap=InputEventScreenTouch.new()
	tap.pressed=true
	check(not hud.button_rect().intersects(screen.touch_layout.bounds.reload),"mobile build action clears reload")
	tap.position=hud.global_position+hud.button_rect().get_center()
	screen._input(tap)
	tap.position=hud.global_position+hud.size/2-Vector2(90,0)
	screen._input(tap)
	tap.pressed=false
	screen._input(tap)
	check(hud.blueprint=="mg_a","touch selection")
	var point:Vector2=a.position+Vector2(155,0)
	hud.touch_point=screen.world_to_hud(point)-hud.global_position
	hud.place()
	hud.touch_point = Vector2.ZERO
	await physics_frame
	hud.refresh()
	var cmd={"fire":true,"secondary":false,"target":point}
	hud.filter_command(cmd)
	check(cmd.has("build_kind") and not cmd.fire and cmd.build_point.is_equal_approx(point),"confirm consumes swing and keeps clicked point")
	w.submit_command(a.actor_id,cmd)
	check(w.commands[a.actor_id].has("build_point"),"authority transport retains blueprint")
	w._apply_command(a,w.commands[a.actor_id])
	w.commands.clear()
	check(eng.sites.size()==1 and not eng.valid_site(a,point),"placement blocks duplicates")
	if eng.sites.is_empty(): quit(1);return
	var site:Dictionary=eng.sites.values()[0]
	var tower:Dictionary=w.ground_defense.towers.back()
	var starting_resources = a.ammo[a.slot]
	for kind in ["mg_a","aa_a"]:
		check(eng.Plans.cost(kind)==300 and eng.Plans.BUILD_STROKES[kind]==15,"15 strokes for 300 "+kind)
	check(not site.online and site.hp==1,"unbuilt tower inactive")
	check(not eng.valid_site(a,a.position+Vector2(420,0)) and not eng.valid_site(a,a.position),"placement bounds")
	var poses=[]
	for i in 670:
		a.order_fire=true
		a.order_target=point
		eng.step_actor(a,1.0/60)
		if i in [11,44]:
			a.visual.update_pose(1.0/60)
			poses.append(a.visual.sprites[eng.TOOL].transform)
		if i==250:check(not site.online and site.hp>1,"partial progress")
	check(poses.size()==2 and poses[0]!=poses[1],"alternating strokes animate tool")
	check(site.hp==site.max_hp and site.online and site.strokes==15 and starting_resources-a.ammo[a.slot]==300,"tower online after consuming 300")
	check(eng.snapshot().builders[eng.sites.keys()[0]] == a.actor_id,"builder survives authority checkpoint")
	var other=w.actors[1]
	other.set_deployment_pending(false)
	other.hp=other.attributes.hp
	other.entry_remaining=0
	other.team=1-a.team
	other.position=point+Vector2(160,0)
	w.spatial.rebuild(w.actors)
	w.ground_defense.tick(0.1)
	check(tower.target==other and tower.wait>0,"completed turret engages enemy")
	check(tower.weapon.tower_builder==a.actor_id and not w.ground_defense.turret_weapon("mg_a").has("tower_builder"),"tower attribution does not change shared profiles")
	var loc:Vector2=a.position+Vector2(0,150)
	check(eng.place(a,"radar",loc),"radar blueprint")
	var radar:Dictionary=eng.sites.values().back()
	check(not eng.detects(a.team,other.position),"unfinished radar silent")
	a.facing=PI/2
	for i in 670:
		a.order_fire=true
		a.order_target=loc
		eng.step_actor(a,1.0/60)
	check(eng.detects(a.team,other.position) and not eng.detects(other.team,other.position),"radar scans only for owner team")
	w.strategic.field=loc
	w.strategic.remaining=10
	check(not eng.detects(a.team,other.position),"jamming disables radar")
	w.strategic.remaining=0
	var state=eng.snapshot()
	eng.reset()
	check(eng.sites.is_empty(),"training reset clears sites")
	eng.restore(state)
	check(eng.sites.size()==2 and eng.detects(a.team,other.position),"site snapshot restoration")
	var restored:Dictionary=eng.sites.values().back()
	var hit={"damageComponents":{"shell":25000.0}}
	w.city.damage_building(restored.body,hit,a)
	check(restored.hp==restored.max_hp,"friendly structure immune to friendly fire")
	w.city.damage_building(restored.body,hit,other)
	check(restored.hp==0 and not eng.detects(a.team,other.position),"destroyed radar immediately offline")
	eng.reset()
	await process_frame
	await physics_frame
	other.elevation=0
	other.team=a.team
	other.position=point
	# This test pauses world physics, so refresh sight after changing the target's team.
	if w.fog_of_war != null: w.fog_of_war.refresh(w)
	var repair_start: float = w.stats_for(a).points
	other.hp=other.attributes.hp-11500
	var remaining_resources = a.ammo[a.slot]
	a.ammo[a.slot] = 0
	a.facing=0
	w.spatial.rebuild(w.actors)
	for i in 30:
		a.order_fire=true
		a.order_target=point
		eng.step_actor(a,1.0/60)
	check(eng.target_at(a,point).get("object")==other,"old site releases collision at reset")
	check(other.hp==other.attributes.hp-1500 and not a.order_fire and a.ammo[a.slot]==0,"10000 HP even without resources")
	a.ammo[a.slot] = remaining_resources
	a.order_fire=true
	eng.step_actor(a,eng.STROKE)
	check(other.hp==other.attributes.hp and a.ammo[a.slot]==remaining_resources,"repair clamps and is free")
	check(w.stats_for(a).points == repair_start + 50 and w.stats_for(a).get("repair_progress") == 1500.0,"actual repairs award points without overfill")
	other.hp -= 8500
	w.repair_ally(a,other,8400)
	check(w.stats_for(a).points == repair_start + 50,"partial repair carries forward")
	w.repair_ally(a,other,100)
	check(w.stats_for(a).points == repair_start + 100,"combined wrench and torch repair score")
	screen.stick_aim_offset=point-a.position
	screen.touch_mode=true
	hud.refresh()
	check(hud.focus.get("friendly",false) and hud.outline!=null and hud.outline.visible,"repair highlight on friendly")
	other.team=1-a.team
	hud.refresh()
	check(hud.focus.is_empty() and (hud.outline==null or not hud.outline.visible),"no repair highlight on enemy")
	a.order_fire=true
	eng.step_actor(a,1.0/60)
	check(a.order_fire and a.tool_motion<0,"enemy falls back to melee")
	a.arsenal.step(0.016)
	check(a.arsenal.melee_active(),"actual melee starts")
	var old_hp:float=other.hp
	other.invulnerable=0
	other.shield_hp=0
	other.guarding=false
	for i in 30:
		a.arsenal.step(1.0/60)
	check(other.hp<old_hp,"enemy takes actual wrench damage")
	check(not w.transport.submit_command(a.actor_id,{"build_kind":"radar","build_point":Vector2.INF}),"reject nonfinite site")
	screen.touch_mode=false
	screen.training_panel.switch_player(session.default_config("RX_78NT_1"))
	a.entry_remaining=0
	a.arsenal.switch_remaining=0
	var subs:Array = a.model.secondary_slots
	check(subs.size()==2,"dual secondary setup")
	var c=InputEventKey.new()
	c.keycode=KEY_C
	c.pressed=true
	screen._input(c)
	wheel.advance(0.35)
	check(wheel.visible and wheel.secondary and wheel.slots==subs,"C opens only secondary wheel")
	number.physical_keycode=KEY_KP_2
	screen._input(number)
	check(screen.requested_secondary_slot==subs[1] and screen.requested_slot<0 and not wheel.visible,"keypad selects secondary directly")
	screen.requested_secondary_slot=-1
	c.pressed=false
	screen._input(c)
	c.pressed=true
	screen._input(c)
	wheel.advance(0.35)
	wheel.point(Vector2.DOWN,0.3)
	c.pressed=false
	screen._input(c)
	check(screen.requested_secondary_slot==subs[1] and not screen.requested_cycle_secondary,"secondary direct selection")
	screen._physics_process(0.016)
	check(w.commands.get(a.actor_id,{}).get("secondary_slot",-1)==subs[1],"secondary command through transport")
	w._apply_command(a,w.commands.get(a.actor_id,{}))
	check(a.secondary_slot==subs[1],"selected secondary applied")
	check(not w.transport.submit_command(a.actor_id,{"secondary_slot":a.slot}),"reject primary as secondary")
	c.pressed=true
	screen._input(c)
	c.pressed=false
	screen._input(c)
	check(screen.requested_cycle_secondary and not wheel.visible,"tap C retains cycle")
	var l3=InputEventJoypadButton.new()
	l3.button_index=JOY_BUTTON_LEFT_STICK
	l3.pressed=true
	screen._input(l3)
	check(wheel.visible and wheel.secondary,"controller secondary wheel opens on press")
	var left=InputEventJoypadButton.new()
	left.button_index=JOY_BUTTON_DPAD_LEFT
	left.pressed=true
	screen._input(left)
	left.pressed=false
	screen._input(left)
	check(wheel.selected==0 and not screen.scoreboard.visible,"controller D-pad previews secondary without opening scoreboard")
	l3.pressed=false
	screen._input(l3)
	check(screen.requested_secondary_slot==subs[0],"controller secondary selected")
	print("ENGINEERING failures=",failures)
	screen.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)
