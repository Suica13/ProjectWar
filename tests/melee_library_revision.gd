extends SceneTree

const Library = preload("res://scripts/core/melee_library.gd")
const Dual = preload("res://scripts/developer/dual_saber_presets.gd")
const Sampler = preload("res://scripts/core/pose_sampler.gd")
const Rules = preload("res://scripts/core/weapon_visual_rules.gd")
const DT := 1.0 / 120.0
var failures := 0
var hits := {}

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	if not ok:
		failures += 1
		print("FAIL ",label)

func contact(_actor, _where, _course, shot):
	if shot.get("id") == Dual.BLUE:
		# One attack_id and one target set per swing, even when its arc is sampled every tick.
		hits[shot.attack_id] = [int(shot.damage),int(shot.damageProfile.direct.dp)]

func test_clips(weapon: Dictionary):
	var model := {"animations": {}, "unit": {}, "weapons":[weapon]}
	var original: Dictionary = model.animations
	for id in Library.clips:
		Library.include_clip(model,id)
		var clip: Dictionary = model.animations[id]
		check(clip.duration>0 and not Sampler.new(clip,1).sample(clip.duration/2).is_empty(),id)
	check(original.is_empty(),"unit assets isolated")
	var custom := {"duration":3.0,"curves":{}}
	var other := {"animations":{"Common_Melee_Double_H":custom},"unit":{},"weapons":[weapon]}
	Rules.apply_animations(other)
	check(is_same(custom,other.animations.Common_Melee_Double_H),"existing rig-specific motion preserved")
	for label in Dual.CHAINS:
		var stages := Dual.stages(weapon,Dual.CHAINS[label])
		var draft := {"unit":{},"animations":{},"weapons":[{"combos":stages}]}
		Rules.apply_animations(draft)
		for stage in stages:
			check(draft.animations.has(stage.clip) and stage.hitEnd>stage.hitStart,label)
			check(stage.swingEffects.all(func(effect):return "Blue" in effect),label+" colour")
			check(stage.sourceWindup < draft.animations[stage.clip].duration,label+" windup")
	print("Sampled ",Library.clips.size()," clips, ",Dual.CHAINS.size()," paired presets")

func test_sweep_and_kicks(world, unit: String, sweep: String):
	var editor=load("res://scripts/developer/developer_session.gd").new()
	editor.status=Label.new()
	for id in Library.MOTION_WEAPONS.values():
		editor._index_melee_template(id)
	editor.load_unit(unit)
	var clips=[sweep,"Common_Kick_A","Common_Kick_A_L"]
	for clip in clips:
		var id=Library.MOTION_WEAPONS[clip]
		editor.slot_selected={id:true}
		editor.slot_default=id
		editor.slot_context={"defaults":"default_main","index":0 if clip==sweep else -1}
		editor.apply_slot()
	var model: Dictionary=editor.preview_model()
	var source=root.get_node("Catalog").definition(unit)
	var old=source.data
	source.data=editor.documents[unit]
	# The battle already cached the two stock kits before this in-memory edit.
	var config: Dictionary=root.get_node("Session").default_config(unit,model.kit)
	config.test_loadout=sweep
	var actor=world.player
	actor.configure(config)
	source.data=old
	editor.status.free()
	editor.free()
	actor.set_deployment_pending(false)
	actor.entry_remaining=0
	actor.presentation_active=true
	actor.visible=true
	actor.set_fog(false,1,true)
	var target=world.actors[1]
	actor.position=Vector2(1830,1500)
	actor.facing=0
	target.position=actor.position+Vector2.RIGHT*48
	world.spatial.rebuild(world.actors)
	for clip in clips:
		var id=Library.MOTION_WEAPONS[clip]
		var slot: int=actor.weapon_ids.find(id)
		check(slot in actor.model.main_slots and actor.model.animations.has(clip),unit+" bound "+id)
		if slot<0:continue
		var kick: bool=clip!=sweep
		var hand: int=actor.model.main_slots[1 if clip=="Common_Kick_A_L" else 0]
		actor.arsenal.reset()
		for i in [hand,slot]:
			actor.slot=i
			actor.visual.weapon_slot=i
			actor.visual.update_pose(0.2)
		var held=actor.weapon_data(hand).id
		var weapon=actor.weapon_data(slot)
		if kick:
			var leg="leftLeg" if clip.ends_with("_L") else "rightLeg"
			check(weapon.requiredParts==[leg] and weapon.combos[0].resistsClashAndTackle,id+" correct leg and protection")
		var sampler=Sampler.new(actor.model.animations[clip],slot)
		if kick:
			var foot="LeftFoot" if clip.ends_with("_L") else "RightFoot"
			check(sampler.sample(0)[foot].y==0 and sampler.sample(0.4)[foot].y>12,id+" extends at contact")
		else:
			check(weapon.combos[0].hitEnd<sampler.duration,id+" full windup, swing and return")
		var began=false
		var stable=true
		var hit=false
		target.hp=500000
		target.shield_hp=0
		target.invulnerable=0
		for tick in 300:
			actor.order_fire=tick==0
			actor.arsenal.step(DT)
			actor.visual.update_pose(DT)
			if actor.arsenal.combo<0:
				if began:break
				continue
			began=true
			stable=stable and actor.visual.attack_clip==clip and actor.visual.visibility_state().heldWeapon==held
			if not hit and actor.arsenal.combo_age>=actor.arsenal.current_stage().hitStart:
				var payload=actor.arsenal.melee_payload
				world.projectile_system.melee(actor,Vector2.RIGHT,payload)
				var after: float=target.hp
				world.projectile_system.melee(actor,Vector2.RIGHT,payload)
				check(after<500000 and after==target.hp,id+" one hit in window")
				hit=true
		check(began and stable and hit and actor.arsenal.combo<0,id+" recovery and held item")

func test_saber_actions(world):
	var session=root.get_node("Session")
	var a=world.player
	var target=world.actors[1]
	var editor=load("res://scripts/developer/developer_session.gd").new()
	editor.status=Label.new()
	for name in ["Thrust_A","Dash_A","Double_DE"]:
		var spin=name=="Double_DE"
		var unit="RX_80PR" if spin else "RX_78_1"
		var id="EF_BeamSaber_"+name
		editor.load_unit(unit)
		editor.slot_selected={id:true}
		editor.slot_default=id
		editor.slot_context={"defaults":"default_main","index":0}
		editor.apply_slot()
		var model=editor.preview_model()
		var source=root.get_node("Catalog").definition(unit)
		var old=source.data
		source.data=editor.documents[unit]
		var cfg=session.default_config(unit,model.kit)
		cfg.test_loadout=id
		a.configure(cfg)
		source.data=old
		a.set_deployment_pending(false)
		a.entry_remaining=0
		a.presentation_active=true
		a.visible=true
		a.set_fog(false,1,true)
		a.arsenal.reset()
		var slot=a.weapon_ids.find(id)
		check(slot in a.model.main_slots,id+" editor loadout")
		if slot<0:continue
		a.slot=slot
		a.visual.weapon_slot=slot
		a.visual.update_pose(.3)
		a.position=Vector2(1800,1350)
		a.facing=0
		a.order_aim=Vector2.RIGHT
		a.velocity=Vector2.ZERO
		target.position=a.position+Vector2.RIGHT*80
		world.spatial.rebuild(world.actors)
		target.hp=500000
		target.shield_hp=0
		target.invulnerable=0
		var began=false
		var move=0.0
		var meshes=true
		var payload={}
		var contacts=0
		for i in 160:
			a.order_fire=i==0
			var prev=target.hp
			a.arsenal.step(DT)
			a.visual.update_pose(DT)
			if a.arsenal.combo<0:
				if began:break
				continue
			began=true
			meshes=meshes and a.visual.energy_sabers.size()==(2 if spin else 1)
			if prev!=target.hp:contacts+=1
			move+=a.arsenal.lunge_velocity().length()*DT
			payload=a.arsenal.melee_payload
		check(began and meshes and a.arsenal.combo<0,id+" drawn and recovered")
		check(contacts==(2 if spin else 1),id+" blade contact count")
		if spin:
			check(payload.get("left_hit_ids",{}).has(target.actor_id) and payload.get("hit_ids",{}).has(target.actor_id),id+" both blades")
		else:
			var expected=220 if name=="Dash_A" else 135
			check(absf(move-expected)<0.01,id+" timed travel")
			target.position=a.position+Vector2.DOWN*105
			world.spatial.rebuild(world.actors)
			var hp=target.hp
			payload.hit_ids.clear()
			world.projectile_system.melee(a,Vector2.RIGHT,payload)
			check(target.hp==hp,id+" no lateral hit")
		print(id," move=",move," contacts=",contacts)
	editor.status.free()
	editor.free()

func test_mobility(world):
	var session=root.get_node("Session")
	var a=world.player
	var fired=[0]
	var count_shot=func(_a,_p,_d,_w):fired[0]+=1
	a.fired.connect(count_shot)
	world.actors[1].position=Vector2(1800,960)
	for kit in ["kit_1","kit_3"]:
		var results=[]
		for dash in [true,false]:
			a.configure(session.default_config("RX_78XX",kit))
			a.set_deployment_pending(false)
			a.entry_remaining=0
			a.presentation_active=true
			a.visible=true
			a.set_fog(false,1,true)
			var slot=a.weapon_ids.find("Action_FastMove")
			check(slot>=0 and a.model.secondary_slots[1]==slot,kit+" secondary mobility slot")
			if slot<0:continue
			a.arsenal.reset()
			a.secondary_slot=slot
			a.facing=0
			a.order_aim=Vector2.RIGHT
			a.velocity=Vector2.ZERO
			a.position=Vector2(1800,1350)
			world.spatial.rebuild(world.actors)
			var origin=a.position
			a.order_secondary=dash
			if not dash:check(world.melee_system.try_tackle(a),kit+" tackle comparison")
			var peak=0.0
			var heat=0.0
			for i in 60:
				a.tick(1.0/60)
				a.order_secondary=false
				peak=maxf(peak,a.velocity.length())
				heat=maxf(heat,a.boost_heat)
				if dash and i==15:check(a.visual.attack_clip=="Common_FastMove",kit+" mobility pose")
				if dash and i==26:
					check(a.arsenal.combo<0 and a.arsenal.weapon_ready[slot]>7.9,kit+" 0.4s burst then cooldown")
					a.order_secondary=true
				if dash and i==29:check(a.arsenal.combo<0,kit+" cannot retrigger")
			results.append([a.position.distance_to(origin),peak,heat])
			if dash:
				check(fired[0]==0 and is_equal_approx(heat,50.0),kit+" movement only and one heat cost")
				a.arsenal.reset()
				a.boost_exhausted=true
				a.order_secondary=true
				a.arsenal.step(DT)
				check(a.arsenal.combo<0,kit+" overheat blocks action")
				a.order_secondary=false
				a.boost_exhausted=false
		print(kit," [distance, peak, heat] dash / tackle ",results)
		if results.size()==2:
			for i in 2:check(results[0][i]>results[1][i],kit+" faster and further")
			check(results[0][2]<results[1][2],kit+" lower heat")
	a.fired.disconnect(count_shot)

func run():
	var catalog=root.get_node("Catalog")
	var editor=load("res://scripts/developer/developer_session.gd").new()
	editor.status=Label.new()
	editor._index_melee_template(Dual.BLUE)
	editor.load_unit("RGM_79G")
	editor.slot_selected={Dual.BLUE:true}
	editor.slot_default=Dual.BLUE
	editor.slot_context={"defaults":"default_main","index":0}
	editor.apply_slot()
	var model: Dictionary=editor.preview_model()
	var weapon: Dictionary=model.weapons[model.main_slots[0]]
	check(weapon.id==Dual.BLUE,"equipped by editor")
	test_clips(weapon)
	var source=catalog.definition("RGM_79G")
	var old=source.data
	source.data=editor.documents["RGM_79G"]
	var session=root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size=1
	session.room.enemies=1
	var world=load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled=false
	world.suspended=false
	var actor=world.player
	actor.configure(session.default_config("RGM_79G",model.kit))
	source.data=old
	editor.status.free()
	editor.free()
	actor.set_deployment_pending(false)
	actor.entry_remaining=0
	actor.presentation_active=true
	actor.visible=true
	actor.set_fog(false,1,true)
	var slot: int=actor.model.main_slots[0]
	check(actor.weapon_data(slot).id==Dual.BLUE,"battle loadout")
	actor.slot=slot
	actor.visual.weapon_slot=slot
	actor.arsenal.reset()
	actor.fired.connect(contact)
	var chain := []
	var paired := true
	var finished := false
	for tick in 360:
		actor.order_fire=tick%12==0 and chain.size()<3
		actor.arsenal.step(DT)
		actor.visual.update_pose(DT)
		if actor.arsenal.combo<0:
			if chain.size()==3:
				finished=true
				break
			continue
		var clip: String=actor.visual.attack_clip
		if chain.is_empty() or chain.back()!=clip:chain.append(clip)
		paired=paired and actor.visual.energy_sabers.size()==2
	check(paired,"both live blade meshes throughout")
	check(finished and chain==["Common_Melee_Double_H","Common_Melee_Double_H_L","Common_Melee_Double_B"],"three swings and clean recovery")
	check(hits.values()==[[20000,1000],[20000,1000],[30000,1500]],"single, single, paired")
	print("Melee chain ",chain," hits ",hits)
	var target=world.actors[1]
	target.configure(session.default_config("RGM_79"))
	target.entry_remaining=0
	target.set_deployment_pending(false)
	target.invulnerable=0
	target.hp=500000
	target.shield_hp=0
	actor.position=Vector2(1830,1500)
	actor.facing=0
	target.position=actor.position+Vector2.RIGHT*48
	world.spatial.rebuild(world.actors)
	for stage in 3:
		actor.arsenal._begin_melee(slot,stage)
		var payload: Dictionary=actor.arsenal.melee_payload
		var before: float=target.hp
		world.projectile_system.melee(actor,Vector2.RIGHT,payload)
		var after: float=target.hp
		world.projectile_system.melee(actor,Vector2.RIGHT,payload)
		check(after<before and target.hp==after,"one contact with target, stage %d"%stage)
	actor.arsenal.reset()
	actor.slot=actor.model.main_slots[1]
	actor.visual.weapon_slot=actor.slot
	actor.visual.update_pose(0.3)
	check(actor.visual.energy_sabers.is_empty(),"sheathed on switch")
	test_sweep_and_kicks(world,"RGM_79","Common_Dash_Saber_Sweep")
	test_sweep_and_kicks(world,"MS_06F","Common_Dash_Hawk_Sweep")
	test_saber_actions(world)
	test_mobility(world)
	world.queue_free()
	await process_frame
	print("MELEE LIBRARY failures=",failures)
	quit(failures)
