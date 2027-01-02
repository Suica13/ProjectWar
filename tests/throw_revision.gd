extends SceneTree
const Rules=preload("res://scripts/core/throw_rules.gd")
const Aim=preload("res://scripts/ui/battle_aim.gd")
var failures:=0
var screen
var world
var actor

func _initialize(): call_deferred("run")

func check(ok,what):
	if not ok: failures+=1
	print("PASS " if ok else "FAIL ",what)

func shot(label):
	if "--shots" not in OS.get_cmdline_user_args(): return
	screen._process(0.2)
	# The test pins its camera instead of using the OS cursor's aim pan.
	screen.scope_pan=Vector2.ZERO
	world.camera.position=actor.position+Vector2(190,0)
	world.camera.offset=Vector2.ZERO
	world.camera.zoom=Vector2.ONE*1.05
	world.camera.reset_physics_interpolation()
	world.camera.reset_smoothing()
	world.camera.force_update_scroll()
	screen.reticle.position=screen.world_to_hud(actor.order_target)
	screen._update_interaction()
	world.elapsed+=0.1
	world.render_rect=Rect2(world.camera.position-Vector2(760,420),Vector2(1520,840))
	world.projectile_system.queue_redraw()
	screen.hud.queue_redraw()
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://Tester/FieldProps/throw_"+label+".png")

func run():
	preload("res://scripts/training/training_session.gd").prepare()
	screen=load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	world=screen.world
	screen.set_physics_process(false)
	world.set_physics_process(false)
	world.ai_enabled=false
	var panel=screen.training_panel
	panel.switch_player(root.get_node("Session").default_config("RGM_79"))
	actor=world.player
	check(Rules.BODY==actor.RADIUS*2.0,"standard MS diameter")
	var original=actor.model.main_slots.duplicate()
	var system=world.projectile_system
	var fields=system.modules.fields
	actor.position=Vector2(1930,1500)
	actor.facing=0
	actor.visual.rotation=0
	actor.entry_remaining=0
	actor.reset_physics_interpolation()
	panel.set_open(true)
	panel.equip_throws()
	check(actor.model.main_slots.size()==3 and not panel.visible,"practice weapon selection")
	var demo=actor.model.weapons.size()
	panel.equip_throws()
	check(actor.model.weapons.size()==demo,"repeat preset does not grow library")
	actor.order_target=actor.position+Vector2.RIGHT*700
	actor.order_aim=Vector2.RIGHT
	world.spatial.rebuild(world.actors)
	for i in 4:await process_frame
	screen.set_process(false)
	for j in 3:
		var i=actor.model.main_slots[j]
		actor.switch_weapon(i)
		actor.arsenal.step(0.7)
		actor.visual.weapon_slot=i
		actor.visual.update_pose(0.1)
		var w=actor.weapon_data()
		var reach=1500 if j==0 else 600
		actor.order_target=actor.position+Vector2.RIGHT*1800
		check(Rules.applies(w) and int(w.tuning.range)==reach,"catalog reach "+str(w.id))
		check(Aim.show_throws(screen),"local preview")
		screen.spectating=true
		check(not Aim.show_throws(screen),"no observer preview")
		screen.spectating=false
		var endpoint=Rules.destination(actor,w,actor.order_target)
		check(endpoint==actor.position+Vector2.RIGHT*reach,"clamp to throw range")
		if j==0:
			var mid=actor.position+Vector2.RIGHT*900
			check(Rules.destination(actor,w,mid)==mid,"retain aimed grenade landing beyond four body lengths")
		check(Rules.destination(actor,w,actor.position+Vector2(32,81))==actor.position+Vector2(32,81),"short aim retained")
		check(actor.arsenal.trigger(i),"throw trigger")
		actor.arsenal.step(0.18)
		check(system.active.is_empty(),"windup before release")
		actor.arsenal.step(0.2)
		if system.active.is_empty():
			check(false,"missing flight")
			continue
		var p=system.active.back()
		check(p.ground and p.destination.is_equal_approx(endpoint),"flight matches marker")
		if j==1: check(p.weapon.projectile.texture.ends_with("/ammo_pack_closed.png"),"flight uses closed case")
		var flight=p.flight
		system.step(flight*0.5)
		check(fields.zones.is_empty() and is_equal_approx(p.position.y-system.visual_position(p).y-p.elevation,Rules.height(0.5)),"airborne midpoint follows preview")
		await shot(["grenade","pack","mine"][j])
		system.step(flight*0.5+0.001)
		if j==0:
			check(p.position.is_equal_approx(endpoint) and p.life>0,"timed grenade rests at marker")
			system.step(p.life+0.01)
			world.effects.clear()
		else:
			check(fields.zones.size()==1 and fields.zones[0].point.is_equal_approx(endpoint),"deploy after landing")
			if j==1:
				check(fields.lid_height(fields.zones[0].age)==16 and system.active.is_empty(),"landing starts with the lid closed")
				fields.step(fields.LID_SECONDS)
				check(fields.lid_height(fields.zones[0].age)==-16 and fields.AMMO_PACK.resource_path.ends_with("/ammo_pack.png"),"lid opens on the original tray")
				await shot("pack_open")
				var initial=actor.position
				actor.position=endpoint-Vector2(40,0)
				actor.order_target=actor.position+Vector2.RIGHT*700
				actor.reset_physics_interpolation()
				actor.arsenal.reserves[i]=0
				fields.step(0.3)
				check(not fields.zones[0].burst,"pickup is manual")
				screen._update_interaction()
				check(screen.focused_pack and screen.interaction_key.text=="G","PC pickup binding")
				await shot("pickup")
				screen.touch_mode=true
				screen._update_interaction()
				check(screen.focused_pack and not screen.interaction_key.visible,"touch pickup prompt")
				screen.touch_mode=false
				world._apply_command(actor,{"interact":true,"target":actor.order_target})
				check(fields.zones[0].burst and actor.arsenal.reserves[i]>0,"G collects landed pack")
				actor.position=initial
				actor.reset_physics_interpolation()
			fields.zones.clear()
		actor.arsenal.step(3.0)
		actor.order_target=actor.position+Vector2.RIGHT*700
	var slot=actor.model.main_slots[1]
	actor.secondary_slot=slot
	actor.slot=0
	check(Aim.show_throws(screen),"secondary preview independent of primary")
	panel.switch_player(root.get_node("Session").default_config("RGM_79"))
	check(actor.model.main_slots==original and not actor.weapon_ids.has("Common_AmmoPack"),"practice never changes kit")
	var resources=preload("res://scripts/core/unit_resources.gd")
	for id in ["Common_Grenade_A","Common_Grenade_B","Common_Grenade_B_Burned","Common_Grenade_D","EF_Grenade_A","ZN_Wappa_C4"]:
		var source=resources.resolve({"$resource":"res://data/library/weapons/"+id+"/weapon.json"})
		var weapon=preload("res://scripts/core/launcher_rules.gd").normalize(source)
		var expected=1100 if id=="ZN_Wappa_C4" else 1500
		check(Rules.applies(weapon) and weapon.tuning.range==expected,"thrown explosive "+id)
		actor.order_target=actor.position+Vector2.RIGHT*1800
		system.fire(actor,actor.position,Vector2.RIGHT,weapon)
		var projectile=system.active.back()
		check(projectile.ground and projectile.destination==actor.position+Vector2.RIGHT*expected,"explosive clamp "+id)
		system.active.clear()
		if id=="Common_Grenade_B":
			check(is_equal_approx(projectile.life,projectile.flight),"grenade B detonates on impact")
			check(weapon.damage==3750 and weapon.explosionDamage==3000,"grenade B direct and area damage")
			check(weapon.tuning.magazine==2 and weapon.tuning.speed==900,"grenade B uses A magazine and speed")
		if id=="Common_Grenade_A":
			source.tuning=source.tuning.duplicate()
			source.tuning.range=875
			var custom=preload("res://scripts/core/launcher_rules.gd").normalize(source)
			system.fire(actor,actor.position,Vector2.RIGHT,custom)
			check(custom.tuning.range==875 and system.active.back().destination==actor.position+Vector2.RIGHT*875,"respect custom grenade range")
			system.active.clear()
	for kit in ["kit_0","kit_1","kit_2"]:
		var kit_model = root.get_node("Catalog").model(root.get_node("Session").default_config("RGM_79GL",kit))
		var grenade = kit_model.weapons.filter(func(w):return w.id=="Common_Grenade_B").front()
		check(grenade.damage==3750 and grenade.explosionDamage==3000 and grenade.parameters.kind=="impact_grenade","kit inherits impact grenade "+kit)
	screen.queue_free()
	await process_frame
	print("THROWS failures=",failures)
	quit(failures)
