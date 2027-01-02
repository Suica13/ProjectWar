extends "res://tests/client_melee_authority_revision.gd"

func run():
	lobby = root.get_node("LobbyClient")
	session = root.get_node("Session")
	var c = session.default_config("RGM_79")
	var formation = [c,c,c,c]
	lobby.battle = {"id":905,"authority":1,"members":[{"id":1,"team":0,"name":"Host","formation":formation},{"id":2,"team":1,"name":"Guest","formation":formation}],"room":{"map":"TRAINING","duration":180},"capacity":2,"seed":1}
	var view = SubViewport.new()
	view.world_2d = World2D.new()
	root.add_child(view)
	for peer in [1,2]:
		lobby.peer_id = peer
		load("res://scripts/network/online_battle.gd").configure_session()
		var w = load("res://scripts/battle_world.gd").new()
		if peer == 1:
			host = w
			root.add_child(w)
		else:
			guest = w
			view.add_child(w)
		w.set_physics_process(false)
		w.set_process(false)
		w.network.set_physics_process(false)
		w.network.phase = "playing"
		w.suspended = false
	verify_charge("RX_78_3","kit_2","Common_Dash_Saber_Spin")
	verify_charge("MS_06FZ","machine_gun","Common_Dash_Hawk_Spin")
	verify_spin("DG",false)
	verify_spin("AALDE",true)
	verify_spin("DG",false,"rightArm")
	verify_spin("AALDE",true,"leftArm")
	verify_kick()
	host.queue_free()
	view.queue_free()
	lobby.battle = {}
	await process_frame
	print("G3/FZ and double dagger network failures=",failures)
	quit(int(failures>0))

func verify_spin(variant:String,rear:bool,broken:String=""):
	reset_pair()
	host.network.melee.accepted_hits.clear()
	var label := "dagger "+variant+" "+("" if broken=="" else broken+" ")
	var slot:int
	for w in [host,guest]:
		var g = w.actors[1]
		g.configure(session.default_config("RX_78XX","kit_3"))
		g.set_deployment_pending(false)
		g.entry_remaining = 0
		g.position = Vector2(1830,1500)
		g.facing = PI/2 if rear else 0
		slot = g.weapon_ids.find("EF_BeamDagger_Double_"+variant)
		if slot < 0:
			check(false,label+"available in RX_78XX")
			return
		g.slot = slot
		g.visual.weapon_slot = slot
		g.arsenal.reset()
		if broken!="":g.broken_parts[broken] = true
		w.actors[0].position = g.position + (Vector2.UP if rear else Vector2.RIGHT)*115
		w.actors[0].hp = 100000
		w.spatial.rebuild(w.actors)
	var blade = guest.player.arsenal
	check(not blade.damage_blocked(slot),label+"can still swing")
	blade._begin_melee(slot,0 if variant=="DG" else 2)
	var stage: Dictionary = blade.current_stage()
	check(is_equal_approx(stage.spinDuration,0.24) and is_equal_approx(stage.hitStart,0.25/1.5),label+"passive shortens the complete sweep")
	var hits = func():return guest.network.owners.outbox.filter(func(e):return e[1][0]=="melee_hit")
	if broken=="":
		blade._step_melee(.34/1.5)
		check(hits.call().is_empty(),label+"no contact before either blade reaches target")
		blade._step_melee(.09/1.5)
		var first:Array = hits.call()
		check(first.size()==1 and first[0][1][7].get("spin_left",false)==rear,label+"first blade follows facing and spin")
		for tick in 20: blade._step_melee(.01)
	else:
		# A skipped frame must cover both edges of the hit window.
		blade._step_melee(.66)
	var packets:Array = hits.call()
	check(packets.size()==(2 if broken=="" else 1),label+"one hit per intact arm")
	for packet in packets:
		var weapon:Dictionary = packet[1][7]
		check(weapon.damage==15000 and weapon.damageProfile.direct.dp==750,label+"damage per blade")
		if broken!="":
			check(weapon.get("spin_left",false)==(broken=="rightArm"),label+"broken blade excluded")
	deliver()
	var seen:Dictionary = host.network.melee.accepted_hits
	check(seen.size()==1 and seen.values()[0].targets.size()==packets.size() and host.player.hp<100000,label+"authority receives each blade of one attack")
	var after = host.player.hp
	for packet in packets:host.network.melee.accept(host.actors[1],packet[1])
	check(host.player.hp==after,label+"authority ignores blade retransmission")
	if broken!="" and not packets.is_empty():
		var late:Array = packets[0][1].duplicate(true)
		late[7].spin_left = broken=="leftArm"
		host.network.melee.accept(host.actors[1],late)
		check(host.player.hp==after and seen.values()[0].targets.size()==1,label+"authority rejects late contact from detached arm")

func verify_kick():
	reset_pair()
	for w in [host,guest]:
		var g = w.actors[1]
		g.configure(session.default_config("RX_78XX","kit_1"))
		g.set_deployment_pending(false)
		g.entry_remaining = 0
		g.slot = g.weapon_ids.find("GBO2_Common_Kick_A_Extended")
		g.visual.weapon_slot = g.slot
		g.arsenal.reset()
	guest.player.order_fire = true
	guest.player.arsenal.step(1.0/60)
	guest.player.order_fire = false
	deliver()
	var replica = host.actors[1]
	check(replica.arsenal.current_stage().get("clip")=="Common_Kick_A_Extended","replicated kick uses the extended leg animation")
	check(host.melee_system.native.protected_swing(replica.state_kernel),"replica protects kick from both interactions")
	verify_late_contact("Pixy kick",replica)

func verify_charge(unit_id,kit,clip):
	reset_pair()
	host.network.melee.accepted_hits.clear()
	for w in [host,guest]:
		var g = w.actors[1]
		g.configure(session.default_config(unit_id,kit))
		g.set_deployment_pending(false)
		g.entry_remaining = 0
		g.position = Vector2(1830,1500)
		g.facing = 0
		g.slot = g.model.main_slots[2 if unit_id == "RX_78_3" else 0]
		g.visual.weapon_slot = g.slot
		g.arsenal.reset()
		w.actors[0].position = g.position + Vector2.RIGHT*135
		w.actors[0].hp = 100000
		w.spatial.rebuild(w.actors)
	var owner = guest.player
	var replica = host.actors[1]
	check(not owner.arsenal.cycle_mode(owner.slot) and owner.arsenal.plans[owner.slot].charge==2,"owner always has high output")
	owner.order_fire = true
	for i in 125: owner.arsenal.step(1.0/60.0)
	deliver()
	check(replica.arsenal.charge>=2 and replica.arsenal.charge_slot==owner.slot,"host sees held blade")
	owner.order_fire = false
	for i in 16: owner.arsenal.step(1.0/60.0)
	deliver()
	check(replica.arsenal.current_stage().get("chargedMelee",false),"host resolves charged branch")
	var stage = replica.arsenal.current_stage()
	check(stage.clip==clip and stage.clip==owner.arsenal.current_stage().clip and is_equal_approx(stage.additionalMovementBaseDistance,owner.arsenal.current_stage().additionalMovementBaseDistance),"host resolves spin and matches charged lunge")
	check(stage.dpDamage==1750 and stage.sweepScale==1.2,unit_id+" replicated charge DP and radius")
	check(host.melee_system.native.protected_swing(replica.state_kernel),unit_id+" replicated full swing is protected without a local payload")
	var hits = guest.network.owners.outbox.filter(func(e):return e[1][0]=="melee_hit")
	check(not hits.is_empty() and hits[0][1][7].damage==60000 and hits[0][1][7].damageProfile.direct.dp==1750,unit_id+" hit packet carries full damage and DP")
	var after = host.player.hp
	check(100000-after>20000,"host accepts charged hit")
	deliver()
	check(host.player.hp==after,"no second hit on retransmission")
	snapshot()
	check(guest.actors[0].hp==after,"guest receives confirmed damage")
	verify_late_contact(unit_id,replica)

func verify_late_contact(unit_id,replica):
	# Force reports from a peer that saw the earlier, vulnerable pose. A late
	# packet must not rewind the protected actor into a clash or paired counter.
	var system = host.melee_system
	var opponent = host.player
	opponent.stun_remaining = 0
	opponent.arsenal.reset()
	replica.shield_hp = 0
	replica.invulnerable = 0
	replica.knockback = Vector2.ZERO
	var before = replica.hp
	var at = replica.position
	var event := ["melee_pair","clash",replica.actor_id,host.network.owners.epoch(replica),opponent.position,at + Vector2(30,0),0,replica.slot,"stale"]
	lobby.peer_id = 1
	host.network.melee.accept(opponent,event)
	check(system.clashes.is_empty() and replica.position == at,unit_id+" delayed clash rejected")
	event[1] = "tackle_counter"
	host.network.melee.accept(opponent,event)
	check(replica.hp < before and replica.position == at and replica.stun_remaining <= 0 and replica.knockback == Vector2.ZERO and system.native.protected_swing(replica.state_kernel),unit_id+" delayed tackle still deals HP damage without breaking the swing")
	lobby.peer_id = 2
