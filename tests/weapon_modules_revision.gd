extends "res://tests/client_melee_authority_revision.gd"

func weapon(id: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/library/weapons/"+id+"/weapon.json"))

func ready_actor(actor,id,point):
	actor.configure(session.default_config(id))
	actor.set_deployment_pending(false)
	actor.position=point
	actor.entry_remaining=0
	actor.invulnerable=0
	actor.shield_hp=0
	actor.facing=0
	actor.order_aim=Vector2.RIGHT
	actor.order_target=point+Vector2.RIGHT*460
	actor.arsenal.reset()
	actor.visual.update_pose(0.01)

func run():
	lobby=root.get_node("LobbyClient")
	session=root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var world=load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled=false
	var a=world.player
	var b=world.actors[1]
	b.team=1-a.team
	var start=Vector2(1830,1500)
	var system=world.projectile_system
	var modules=system.modules
	var fields=modules.fields
	ready_actor(b,"RGM_79",start+Vector2.RIGHT*460)
	ready_actor(a,"RGM_79",start)
	world.spatial.rebuild(world.actors)
	var hp=b.hp
	b.health.ignite(2.25,a,{"id":"burn"})
	b.health.ignite(2.25,a,{"id":"burn"})
	for i in 23:b.health.step(0.1)
	check(absf(hp-b.hp-450)<0.01 and b.burn_remaining==0,"burn fixed DPS, final fraction and refresh")
	check(not world.effects.any(func(fx):return fx.asset=="Burned_1"),"burn ticks leave no stationary duplicate")
	ready_actor(a,"RGM_79",start)
	a.motor.boost_held=false
	a.motor.boost_cooldown=0
	a.burn_remaining=3
	a.order_move=Vector2.RIGHT
	a.order_boost=true
	a.motor.step(0.1)
	check(absf(a.boost_heat-(a.motor.boost_start_use+0.1*a.motor.boost_use)*1.25)<0.01,"burn boost use")
	a.order_boost=false
	var before=a.boost_heat
	a.motor.step(0.05)
	check(absf(before-a.boost_heat-0.05*a.motor.boost_recover)<0.01,"unpenalized recovery")
	for id in ["EF_RX_78GP02A_Bombing_Nuke","ZN_MS_06C_Bombing_Nuke"]:
		var n=weapon(id)
		n.erase("disabled")
		system.fire(a,start,Vector2.RIGHT,n)
		check(system.active.is_empty(),"disabled "+id)
	system.fire(a,start,Vector2.RIGHT,weapon("EF_GP_03D_MSL_ASP"))
	check(modules.groups.is_empty(),"special pod only allowed on GP03D")
	for id in ["EF_90mmMG","ZN_120mmMG","Common_ArmMG","EF_RX_78_NT_1_ArmMG","Common_DoubleVulcan_MS","ZN_Shotgun"]:
		var gun=weapon(id)
		var original=gun.projectile.duplicate(true)
		system.fire(a,start,Vector2.RIGHT,gun)
		var shot=system.active.back()
		var art=shot.weapon.projectile
		check(art.texture==original.texture and art.scale==original.scale and art.forwardOffset==original.forwardOffset,id+" retains round size and offset")
		check(art.fxStyle=="machine" and not art.get("tracer",false) and shot.trail_data==original.trail,id+" only authored tracer")
		system.restore_snapshot({"weapon":{"category":gun.category,"projectile":art},"id":id,"position":start,"direction":Vector2.RIGHT,"life":1.0,"age":0.1})
		var replica=system.active.back()
		check(replica.trail_data==shot.trail_data and replica.trail_style==shot.trail_style and replica.bolt_tint.a==0,id+" remote tracer parity")
		check(gun.projectile==original,id+" unchanged source")
		system.active.clear()
	for row in [["RX_78NT_1","EF_NT_1_ArmMG",10,30],["FA_78NT_1","EF_RX_78_NT_1_ArmMG",10,30],
			["MS_14JG","Common_ArmMG",10,30],["RX_78_6","Common_ArmGL",2,6],
			["RX_78_7","Common_ArmGL_L",2,6],["MS_14G_VD","Common_ArmGrenadeLauncher",2,6],
			["RX_78_7","Common_ArmBR_Pink",2,20],["RX_78_4","Common_ArmBR_Pink",2,20]]:
		ready_actor(a,row[0],start)
		var index=a.weapon_ids.find(row[1])
		var arm=a.weapon_data(index)
		a.secondary_slot=index
		a.order_fire=false
		a.order_secondary=true
		for frame in 95:a.arsenal.step(1.0/60)
		a.order_secondary=false
		check(system.active.size()==row[2],row[0]+" "+row[1]+" single burst on hold")
		check(a.arsenal.capacity(index)==row[3],row[1]+" capacity")
		if arm.has("heat"):
			check(arm.heat.perShot==30 and a.arsenal.reserves[index]==18 and a.arsenal.heats[index]>45,row[0]+" 30 heat and 20 rounds")
		else:
			check(a.ammo[index]==row[3]-row[2] and a.arsenal.reserves[index]==row[3]*3,row[1]+" loaded and three spare magazines")
		system.active.clear()
	for id in ["RX_79_BD_1","RX_79_BD_2","RX_79_BD_2_NMBS","RX_79_BD_3","RGM_79S"]:
		ready_actor(a,id,start)
		var index=a.weapon_ids.find("EF_RGM_79S_MS_Line" if id=="RGM_79S" else "EF_RX_79_BD_ChestMS_Line")
		var w=a.weapon_data(index)
		check(w.get("delivery",{}).get("kind")=="wire" and (index in a.model.main_slots or index in a.model.secondary_slots),id+" wired slot")
		system.fire(a,start,Vector2.RIGHT,w)
		a.order_target=start+Vector2(350,150)
		system.step(0.05)
		check(system.active.size()==1 and system.active[0].direction.y>0,id+" steering")
		check(w.projectile.trackingSeconds==1.0,id+" one second of wire steering")
		var missile=system.active[0]
		missile.age=1.0
		var heading=missile.direction
		var last_pos=missile.position
		a.order_target=start+Vector2(350,-150)
		system.step(0.05)
		check(system.active.size()==1 and missile.direction.is_equal_approx(heading) and missile.position!=last_pos,id+" coasts after wire steering expires")
		system.active.clear()
	for id in ["MAN_08","MAN_03","MSN_02","MSN_01","MS_06Z"]:
		ready_actor(a,id,start)
		ready_actor(b,"RGM_79",start+Vector2.RIGHT*460)
		world.spatial.rebuild(world.actors)
		var slot=a.secondary_slot
		var w=a.weapon_data(slot)
		check(not a.arsenal.trigger(slot),id+" lock required")
		b.fog_hidden=true
		a.arsenal._update_lock(slot,1.1)
		check(a.arsenal.lock_progress[slot]==0,id+" hidden enemy ignored")
		b.fog_hidden=false
		a.arsenal._update_lock(slot,0.5)
		check(a.arsenal.lock_progress[slot]>0 and not a.arsenal.trigger(slot),id+" partial lock")
		a.arsenal._update_lock(slot,0.6)
		check(a.arsenal.trigger(slot),id+" full lock")
		a.arsenal.step(0.4)
		check(modules.groups.size()==1 and system.active.is_empty(),id+" travels before attacking")
		if modules.groups.is_empty():continue
		var g=modules.groups[0]
		var n=w.delivery.count
		var points=[]
		modules.step(0.73)
		for i in int(n):points.append(modules._position(g,i))
		check(points[0].distance_to(points[1])>50 and system.active.size()==1 and system.active[0].start.distance_to(start)>100,id+" independent muzzle")
		modules.restore(codec.unpack(codec.pack({"rows":modules.snapshot()})).rows)
		check(modules.groups.size()==1 and modules.groups[0].target==b,id+" group snapshot")
		for i in 75:modules.step(0.1)
		check(system.active.size()==int(w.delivery.shots) and modules.groups.is_empty() and modules.detached.is_empty(),id+" salvos and recall")
		system.active.clear()
	ready_actor(a,"RX_78GP03D",start)
	var fx=world.propulsion_fx
	var rear=a.visual.sprites.Crotch_D
	var ports=[Vector2(154.5,259.5),Vector2(208.5,259.5),Vector2(170.5,270.5),Vector2(192.5,270.5)]
	var outlets=fx.mounts(a)
	check(outlets.size()==ports.size(),"GP03D has four rear exhausts")
	for j in mini(ports.size(),outlets.size()):
		var actual=fx.exhaust_frame(a)*(Vector2(outlets[j].y,outlets[j].x)*fx.outlet_scale(a))
		check(actual.distance_to(rear.to_global(rear.get_rect().position+ports[j]))<0.1,"GP03D nozzle "+str(j)+" follows rear plate")
	var pod=a.weapon_data(a.weapon_ids.find("EF_GP_03D_MSL_AMS"))
	system.fire(a,start,Vector2.RIGHT,pod)
	a.visual.update_pose(0.05)
	check(a.visual.sprites.MSC_L_2_B.visible and not a.visual.sprites.MSC_L_2_A.visible,"launch bay opens")
	for key in ["MSC_L","MSC_R"]:
		var sprites=a.visual.sprites
		check(absf(angle_difference(sprites[key+"_2_B"].global_rotation,sprites[key].global_rotation))<0.001,key+" open lid aligned with bay")
	modules.step(0.7)
	check(system.active.is_empty(),"pod deploy phase")
	modules.step(2.5)
	check(system.active.size()==24 and modules.groups.is_empty() and system.active.all(func(p):return p.direction.x<0),"pod 24 reverse missiles")
	check(system.active.all(func(p):return is_same(p.trail_data,system.AMS_TRAIL)),"AMS children use thin continuous trails")
	a.visual.update_pose(0.05)
	check(a.visual.sprites.MSC_L_2_A.visible and not a.visual.sprites.MSC_L_2_B.visible,"launch bay closes")
	system.active.clear()
	var asp=a.weapon_ids.find("EF_GP_03D_MSL_ASP")
	check(asp in a.model.main_slots,"special pod equipped")
	system.fire(a,start,Vector2.RIGHT,a.weapon_data(asp))
	modules.step(1.2)
	check(system.active.size()==3 and system.active[0].direction.y<0 and system.active[2].direction.y>0,"three-way pod split")
	check(system.active.all(func(p):return not is_same(p.trail_data,system.AMS_TRAIL)),"ASP keeps heavy missile trails")
	system.active.clear()
	var chain=a.weapon_data(a.weapon_ids.find("Common_DemolitionChain_Back_Space_GP_03D"))
	system.fire(a,start,Vector2.RIGHT,chain)
	check(fields.zones.size()==1 and fields.zones[0].cable.size()>4,"single cable")
	modules.restore(codec.unpack(codec.pack({"rows":modules.snapshot()})).rows)
	check(fields.zones.size()==1 and fields.zones[0].has("cable"),"cable replicated")
	b.position=start-Vector2.RIGHT*235
	world.spatial.rebuild(world.actors)
	hp=b.hp
	fields.step(0.9)
	check(b.hp==hp,"no cable contact damage")
	fields.step(0.5)
	check(b.hp<hp and fields.zones[0].hit.count(b.actor_id)==1,"cable chain reaction hits once")
	fields.zones.clear()
	for unit in ["RGM_79SP2","RGM_79SC","RGM_79SP2_WD"]:
		ready_actor(a,unit,start)
		a.slot=a.model.main_slots[1]
		a.visual.weapon_slot=a.slot
		for scoped in [false,true,false]:
			a.order_scoped=scoped
			a.visual.update_pose(0.05)
			check(a.visual.sprites.Eye.visible!=scoped and a.visual.sprites.Eye_AimMode.visible==scoped,unit+" visor "+str(scoped))
	for unit in ["RAG_79","RAG_79_G1"]:
		ready_actor(a,unit,start)
		var layer="AnchorL_2" if unit=="RAG_79" else "AnchorR_2"
		var anchor_id="EF_RAG_79_Anchor_L" if unit=="RAG_79" else "EF_RAG_79_Anchor"
		var anchor_slot=a.weapon_ids.find(anchor_id)
		check(anchor_slot>=0,unit+" anchor equipped")
		if anchor_slot<0: continue
		var anchor=a.weapon_data(anchor_slot)
		system.fire(a,start,Vector2.RIGHT,anchor)
		a.visual.update_pose(0.05)
		check(not a.visual.sprites[layer].visible,unit+" anchor away")
		system.active.clear()
		system.step(1.0)
		a.visual.update_pose(0.05)
		check(a.visual.sprites[layer].visible,unit+" anchor returned")
	for unit in ["RX_81LA","RX_81LA_IMBA","RX_81FC","YMS_15"]:
		ready_actor(a,unit,start)
		var id="EF_BeamSaber_Double_BBLDF" if unit.begins_with("RX_81LA") else "EF_BeamLancer_Double_DF" if unit=="RX_81FC" else "ZN_YMS_15_BeamSaber_B3"
		var attack=a.weapon_data(a.weapon_ids.find(id))
		check(attack.combos.size()==(3 if unit.begins_with("RX_81LA") else 1) and attack.combos.back().strikes==(3 if unit=="YMS_15" else 2),unit+" grouped strikes")
	world.spatial.rebuild(world.actors)
	var mine=weapon("Common_MineLauncher_Continuous_Front_Space_YMS_15")
	ready_actor(a,"YMS_15",start)
	b.position=start+Vector2.RIGHT*420
	world.spatial.rebuild(world.actors)
	hp=b.hp
	a.order_target=b.position
	system.fire(a,start,Vector2.RIGHT,mine)
	check(fields.zones.is_empty() and system.active.size()==4,"mines fly before becoming active fields")
	for i in 32:system.step(1.0/60)
	check(fields.zones.size()==4,"four mines")
	fields.step(0.8)
	check(b.hp==hp,"arming delay")
	fields.step(0.65)
	check(b.hp<hp,"mine detonates near enemy")
	fields.zones.clear()
	var fire=weapon("Common_Grenade_B_Burned")
	var effect_count=world.effects.size()
	system.impact({"weapon":fire,"owner":a,"position":b.position,"direction":Vector2.RIGHT,"start":start},null,start)
	check(fields.zones.size()==1 and b.burn_remaining==3 and a.burn_remaining==0,"incendiary impact")
	check(not world.effects.slice(effect_count).any(func(fx):return fx.attachment.has("shell_hit")),"fire owns the ignition flash")
	b.burn_remaining=0
	fields.step(0.26)
	check(b.burn_remaining==3,"field reignites")
	fields.zones.clear()
	b.burn_remaining=0
	ready_actor(b,"RGM_79",start+Vector2.RIGHT*460)
	world.spatial.rebuild(world.actors)
	var barrage=weapon("ZN_4XMSL")
	fields.spawn(a,barrage,b.position,barrage.warhead,false)
	hp=b.hp
	fields.step(0.5)
	check(b.hp<hp,"secondary barrage pulse")
	fields.zones.clear()
	var diffuse=weapon("EF_PublicClass_BeamDiffusionMS")
	fields.spawn(a,diffuse,start.lerp(b.position,0.5),diffuse.warhead,false)
	var beam={"type":"beam","damage":1500.0,"damageComponents":{"beam":1500.0}}
	check(fields.attenuate(beam,start,b.position).damage==750 and beam.damage==1500,"beam attenuation without mutating source")
	fields.zones.clear()
	var leader=weapon("ZN_MA_06_Leader")
	a.order_target=b.position
	system.fire(a,start,Vector2.RIGHT,leader)
	for i in 32:system.step(0.02)
	check(fields.zones.size()==1 and b.stun_remaining>0,"electric net at target")
	fields.zones.clear()
	a.position=b.position+Vector2.LEFT*70
	world.spatial.rebuild(world.actors)
	b.stun_remaining=0
	system.fire(a,a.position,Vector2.RIGHT,weapon("Common_EyeFlash"))
	check(b.stun_remaining==2,"flash in radius")
	fields.zones.clear()
	var scan=weapon("SonarScan")
	fields.spawn(a,scan,a.position,scan.delivery,false)
	b.over_water=false
	check(not fields.detects(a.team,b),"dry target hidden from sonar")
	b.over_water=true
	check(fields.detects(a.team,b),"wet target sonar")
	world.queue_free()
	await process_frame
	await online()
	print("weapon modules failures=",failures)
	quit(1 if failures else 0)

func online():
	var c=session.default_config("RGM_79")
	var formation=[c,c,c,c]
	lobby.battle={"id":906,"authority":1,"members":[{"id":1,"team":0,"name":"Host","formation":formation},{"id":2,"team":1,"name":"Guest","formation":formation}],"room":{"map":"TRAINING","duration":180},"capacity":2,"seed":1}
	var view=SubViewport.new()
	view.world_2d=World2D.new()
	root.add_child(view)
	for peer in [1,2]:
		lobby.peer_id=peer
		load("res://scripts/network/online_battle.gd").configure_session()
		var w=load("res://scripts/battle_world.gd").new()
		if peer==1:
			host=w
			root.add_child(host)
		else:
			guest=w
			view.add_child(guest)
		w.set_physics_process(false)
		w.set_process(false)
		w.network.set_physics_process(false)
		w.network.phase="playing"
		w.suspended=false
	reset_pair()
	check_online_pack()
	reset_pair()
	check_remote_throw()
	reset_pair()
	guest.network.compact_inputs=true
	for peer_world in [host,guest]:
		var pilot=peer_world.actors[1]
		pilot.model=pilot.model.duplicate()
		pilot.model.main_slots=[0,1,2,3,4]
		pilot.model.secondary_slots=[5,6,7,8,9]
		pilot.secondary_slot=5
		pilot.arsenal.reset()
	guest.player.arsenal.select_secondary(9)
	deliver()
	check(host.actors[1].secondary_slot==9,"host accepts fifth secondary from compact client input")
	snapshot()
	check(guest.player.secondary_slot==9,"host snapshot retains fifth secondary")
	for w in [host,guest]:
		ready_actor(w.actors[1],"MAN_08",Vector2(1830,1500))
		w.actors[0].position=Vector2(2290,1500)
		w.spatial.rebuild(w.actors)
	var local=guest.player
	local.arsenal._update_lock(local.secondary_slot,1.1)
	check(local.arsenal.trigger(local.secondary_slot),"client bit launch")
	local.arsenal.step(0.4)
	deliver()
	deliver()
	check(host.projectile_system.modules.groups.size()==1 and host.network.owners.shot_records.is_empty(),"one authoritative deployment")
	lobby.peer_id=1
	host.projectile_system.modules.step(0.73)
	snapshot()
	check(guest.projectile_system.modules.groups.size()==1 and guest.projectiles.size()==1,"owner receives group and child shot")
	snapshot()
	check(guest.projectiles.size()==1,"owner does not duplicate child shots")
	lobby.peer_id=1
	var hp=host.player.hp
	for i in 18:host.projectile_system.step(0.016)
	check(host.player.hp<hp,"host applies remote bit damage")
	host.queue_free()
	view.queue_free()
	await process_frame

func check_online_pack():
	# Use a regular equipped weapon as an editor-authored dispenser on both peers.
	for w in [host,guest]:
		var dispenser=w.actors[0]
		dispenser.position=Vector2(1830,1500)
		var definition=dispenser.weapon_data(1).duplicate(true)
		definition.delivery={"kind":"ammo_pack"}
		preload("res://scripts/core/weapon_modules.gd").configure(definition)
		dispenser.arsenal.active_weapons[1]=definition
		w.actors[1].position=Vector2(2150,1500)
		w.actors[1].arsenal.reserves.fill(0)
		w.spatial.rebuild(w.actors)
	deliver()
	lobby.peer_id=1
	var modules=host.projectile_system.modules
	host.player.order_target=Vector2(1930,1500)
	host.projectile_system.fire(host.player,host.player.position,Vector2.RIGHT,host.player.weapon_data(1))
	snapshot()
	check(guest.projectiles.size()==1 and guest.projectile_system.modules.fields.zones.is_empty(),"pack in flight on guest")
	lobby.peer_id=1
	host.projectile_system.step(0.2)
	snapshot()
	check(guest.projectile_system.modules.fields.zones.size()==1,"authored ammo pack replicated to guest")
	guest.player.position=Vector2(1930,1500)
	deliver()
	lobby.peer_id=1
	host.spatial.rebuild(host.actors)
	modules.step(0.15)
	snapshot()
	var remote_fields=guest.projectile_system.modules.fields
	check(remote_fields.lid_height(remote_fields.zones[0].age)==modules.fields.lid_height(modules.fields.zones[0].age) and remote_fields.lid_height(remote_fields.zones[0].age)<0,"snapshot resumes the opening lid without replaying touchdown")
	lobby.peer_id=1
	check(host.network.events.all(func(event):return event[0]!="supply"),"remote owner must interact before receiving a grant")
	host.interact(host.actors[1])
	var grants=host.network.events.filter(func(event):return event[0]=="supply")
	check(grants.size()==1,"host sends one supply grant to remote owner")
	snapshot()
	var expected=ceili(guest.player.arsenal.reserve_capacity(1)*0.25)
	check(expected>0 and guest.player.arsenal.reserves[1]==expected,"remote ammo pickup reaches the owning client")
	host.network.events.clear()
	deliver()
	lobby.peer_id=1
	modules.step(0.4)
	snapshot()
	check(guest.projectile_system.modules.fields.zones.is_empty() and guest.player.arsenal.reserves[1]==expected and host.actors[1].arsenal.reserves[1]==expected,"consumed pack disappears without double grant")

func check_remote_throw():
	# Release to the right, then immediately turn and move before the host
	# receives the input. A late state update must not steer the throw.
	for compact in [true,false]:
		for w in [host,guest]:
			var a=w.actors[1]
			a.configure(session.default_config("YMS_15"))
			a.set_deployment_pending(false)
			a.entry_remaining=0
			a.position=Vector2(1850,1500)
			a.order_target=a.position+Vector2(900,0)
			w.spatial.rebuild(w.actors)
		lobby.peer_id=2
		guest.network.compact_inputs=compact
		var owner=guest.player
		var slot=owner.weapon_ids.find("Common_MineLauncher_Continuous_Front_Space_YMS_15")
		var gun=owner.weapon_data(slot).duplicate(true)
		gun.runtime_slot=slot
		guest._fire(owner,owner.position,Vector2.RIGHT,gun)
		check(guest.projectiles.size()==4,"guest predicts the thrown mines")
		owner.position+=Vector2.DOWN*24
		owner.order_target=owner.position+Vector2.DOWN*150
		deliver()
		check(host.projectiles.size()==4 and host.projectiles.back().destination==Vector2(2450,1500),"host retains release target after turn, compact="+str(compact))
		snapshot()
		check(guest.projectiles.size()==4,"snapshot does not duplicate predicted throws")
		for w in [host,guest]:
			lobby.peer_id=1 if w==host else 2
			w.projectile_system.step(0.8)
		check(guest.projectile_system.modules.fields.zones.is_empty() and host.projectile_system.modules.fields.zones.size()==4,"authority places mines only once")
		snapshot()
		check(guest.projectile_system.modules.fields.zones.size()==4,"guest sees landed mines")
		for w in [host,guest]:
			w.projectile_system.modules.restore([])
			w.projectiles.clear()
		host.network.events.clear()
