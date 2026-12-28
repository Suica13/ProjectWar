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
	host.queue_free()
	view.queue_free()
	lobby.battle = {}
	await process_frame
	print("G3/FZ network failures=",failures)
	quit(int(failures>0))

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
	check(stage.dpDamage==1500 and stage.sweepScale==1.2,unit_id+" replicated charge DP and radius")
	var after = host.player.hp
	check(100000-after>20000,"host accepts charged hit")
	deliver()
	check(host.player.hp==after,"no second hit on retransmission")
	snapshot()
	check(guest.actors[0].hp==after,"guest receives confirmed damage")
