extends SceneTree
var failures:=0
var shots:=[]
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
	print("PASS " if ok else "FAIL ",label)
	if not ok:failures+=1

func equip(a,uid,kit):
	a.configure({"unit":uid,"kit":kit,"shield":true})
	a.set_deployment_pending(false)
	a.invulnerable=0
	a.entry_remaining=0
	a.visible=true
	a.presentation_active=true
	a.position=Vector2(1600,1600)
	a.facing=0
	a.visual.rotation=0
	a.visual.weapon_slot=a.slot
	a.visual.update_pose(0)
	a.order_aim=Vector2.RIGHT
	a.order_fire=false
	a.order_secondary=false
	shots.clear()

func capture(a,label):
	if "--unit-capture" not in OS.get_cmdline_user_args():return
	var vp=SubViewport.new()
	vp.size=Vector2i(400,320)
	vp.transparent_bg=false
	vp.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var clone=load("res://scripts/gm_visual.gd").new()
	clone.actor=null
	clone.model=a.model
	clone.weapon_slot=a.slot
	vp.add_child(clone)
	clone.scale=Vector2.ONE*5
	clone.rotation=0
	clone.position=Vector2(165,160)
	clone.update_pose(0)
	await process_frame
	await RenderingServer.frame_post_draw
	vp.get_texture().get_image().save_png("res://Tester/check-"+label+".png")
	vp.queue_free()

func run():
	var s=root.get_node("Session")
	var c=root.get_node("Catalog")
	s.reset_formation()
	s.create_room()
	s.room.team_size=1
	s.room.enemies=1
	var screen=load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	var world=screen.world
	world.set_physics_process(false)
	world.ai_enabled=false
	var a=world.player
	a.fired.connect(func(_a,origin,_angle,w):shots.append([origin,w.id]))
	var originals=c.model({"unit":"RX_79_G","kit":"beam_rifle","shield":true})
	for uid in ["RX_78NT_1","MS_06FZ"]:
		var nt=uid=="RX_78NT_1"
		check(c.index.has(uid) and not c.index[uid].wip and c.index[uid].cost==(1300 if nt else 450),uid+" playable and priced")
		var doc=c.definition(uid).data
		var errors=preload("res://scripts/core/authored_catalog.gd").validate(doc)
		check(errors.is_empty(),"valid rig and slots "+str(errors))
		for k in c.index[uid].kits:
			equip(a,uid,k.id)
			check(a.model.unit.id==uid and a.model.base_cost==(1200 if nt else 450) and a.model.cost==k.cost,"spawn "+uid+" "+k.id)
			await capture(a,uid+"-"+k.id)
			var main=a.weapon_data(a.model.main_slots[1])
			print("MODEL ",main.id," ",main.damageProfile.direct," ",main.tuning.interval," ",a.model.main_slots," ",a.model.secondary_slots)
			check(a.slot==a.model.main_slots[1] and a.visual.sprites[main.id].visible,"deployed with visible ranged weapon")
			check(a.visual.muzzle_position(a.slot).x>a.position.x+40,"muzzle ahead of hand")
			if nt: check(a.model.cost==(1250 if k.id=="bazooka" else 1300),"NT-1 kit COST")
			if k.id=="bazooka":
				if nt:
					check(main.damageProfile.area.components.shell==2500 and main.explosionDamageComponents.shell==2500 and main.explosionDamage==2500,"NT-1 bazooka area shell damage")
					var bazooka=JSON.parse_string(FileAccess.get_file_as_string("res://data/library/weapons/EF_HypeBazooka_NT_1/weapon.json"))
					check(bazooka.damageProfile.direct.components.shell==13500,"NT-1 base bazooka direct hit")
					check(main.damageProfile.direct.components.shell==14500,"NT-1 saved projectile tuning")
				else:check(main.damageProfile.direct.components.shell==9000,"FZ bazooka direct hit")
			if nt:
				check(a.motor.forced_injection and a.model.unit.abilities.any(func(ability):return ability.id=="emergency_evasion"),"NT-1 forced injection and dodge")
				if k.id=="beam_rifle":
					var base=JSON.parse_string(FileAccess.get_file_as_string("res://data/library/weapons/EF_RX_78NT_1_BR/weapon.json"))
					check(base.heat.perShot==30 and main.damageProfile.direct.components.beam==12000 and main.tuning.interval==0.5,"NT-1 base beam data")
					check(main.heat.perShot==25 and main.reserveAmmo==30,"NT-1 saved editor tuning")
				var saber=a.weapon_data(0)
				a.slot=0
				a.visual.weapon_slot=0
				a.visual.update_pose(0)
				print("SABER ",a.visual.sprites.EF_BeamSaber_BF.visible," stowed ",a.visual.sprites.Body_BeamSaberR.visible," active ",a.visual.last_visibility.weaponDisplayIndex)
				check(a.visual.sprites.EF_BeamSaber_BF.visible and not a.visual.sprites.Body_BeamSaberR.visible,"saber drawn without stowed copy")
				await capture(a,uid+"-saber")
				a.slot=a.model.main_slots[1]
				a.visual.weapon_slot=a.slot
				check(saber.combos.size()==2 and saber.combos[0].clip=="Common_Melee_B" and saber.combos[1].clip=="Common_Melee_F","BF saber")
				check(a.shield_hp>0 and a.visual.sprites.Shield.visible,"NT-1 shield")
			else:
				var f2=c.model({"unit":"MS_06F2","kit":k.id,"shield":true})
				var old=f2.weapons[f2.main_slots[1]]
				check(main.tuning==old.tuning and (k.id=="bazooka" or main.damageProfile==old.damageProfile),"F2 weapon tuning and machine gun damage")
			check(a.arsenal.trigger(a.slot),"trigger main")
			for tick in 29:a.arsenal.step(1.0/60)
			check(shots.size()>=1,"live main discharge")
	check(originals.weapons[4].damage==10000 and originals.weapons[4].heat.perShot==35,"reference weapon unchanged")
	equip(a,"RX_78NT_1","beam_rifle")
	var sub=a.secondary_slot
	var mg=a.weapon_data(sub)
	var gm=c.model({"unit":"RGM_79","kit":"machine_gun","shield":true})
	check(mg.tuning==gm.weapons[3].tuning and mg.damageProfile==gm.weapons[3].damageProfile,"90mm tuning")
	var left=a.visual.muzzle_position(sub,0)
	var right=a.visual.muzzle_position(sub,1)
	check(left.y<a.position.y and right.y>a.position.y,"opposite wrist muzzles")
	a.order_secondary=true
	a.order_fire=true
	for tick in 52:
		a.arsenal.step(1.0/60)
		a.visual.advance_animation(1.0/60)
		if tick==14:
			a.order_fire=false
			a.visual.update_pose(0)
			check(a.visual.sprites.ArmL_MG.visible and not a.visual.sprites.ArmR_MG.visible and a.visual.attack_clip=="Common_Shoot_A_L","left wrist firing pose")
			check(a.visual.sprites.EF_RX_78NT_1_BR.visible and not a.visual.sprites.EF_RX_78NT_1_BR_NotUsing.visible,"wrist burst leaves the rifle in hand")
			a.parts.break_part(a,"leftArm")
			check(not a.arsenal.wrist_active and a.arsenal.jobs.is_empty(),"arm loss cancels burst immediately")
	check(shots.size()==3 and shots.all(func(v):return v[1]==mg.id and v[0].y<a.position.y),"cancelled burst never resumes on its own")
	a.order_secondary=false
	a.order_fire=false
	for tick in 15:a.arsenal.step(1.0/60)
	shots.clear()
	a.order_secondary=true
	for tick in 60:
		a.arsenal.step(1.0/60)
		a.visual.advance_animation(1.0/60)
		if tick==14:
			a.visual.update_pose(0)
			check(a.visual.sprites.ArmR_MG.visible and not a.visual.sprites.ArmL_MG.visible and a.visual.attack_clip=="Common_Shoot_A_FA","right wrist firing pose on next trigger")
	check(shots.size()==10 and shots.all(func(v):return v[1]==mg.id and v[0].y>a.position.y),"right wrist burst")
	a.parts.break_part(a,"rightArm")
	check(a.arsenal.damage_blocked(sub) and not a.arsenal.trigger(sub),"both wrists destroyed")
	equip(a,"RX_78NT_1","beam_rifle")
	a.order_secondary=true
	a.order_fire=true
	for tick in 55:a.arsenal.step(1.0/60)
	check(shots.size()==10 and shots.all(func(v):return v[1]==mg.id),"ten shots, no primary overlap")
	a.order_secondary=false
	for tick in 20:a.arsenal.step(1.0/60)
	check(shots.size()==11 and shots.back()[1]=="EF_RX_78NT_1_BR" and a.visual.wrist_until<0,"main resumes with primary pose")
	equip(a,"RX_78NT_1","bazooka")
	a.order_secondary=true
	var held_before = a.visual.active_layers.map(func(l):return l.name)
	for tick in 60:
		a.arsenal.step(1.0/60)
		a.visual.update_pose(1.0/60)
		if tick==14:
			for layer in held_before:
				if "Bazooka" in layer: check(a.visual.sprites[layer].visible,"wrist burst leaves bazooka in hand")
	check(shots.size()==10 and shots.all(func(v):return v[0].y<a.position.y),"healthy burst only uses left")
	equip(a,"RX_78NT_1","beam_rifle")
	a.parts.break_part(a,"rightArm")
	a.order_secondary=true
	for tick in 15:a.arsenal.step(1.0/60)
	check(shots.size()==3 and shots.all(func(v):return v[0].y<a.position.y),"left fires with broken right")
	a.parts.break_part(a,"leftArm")
	for tick in 50:a.arsenal.step(1.0/60)
	check(shots.size()==3 and a.arsenal.damage_blocked(a.secondary_slot),"both arms cancel remaining rounds")
	screen.queue_free()
	await process_frame
	print("NT1 FZ failures=",failures)
	quit(failures)
