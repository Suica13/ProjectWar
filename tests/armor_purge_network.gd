extends SceneTree

var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, label: String):
	if not ok:
		print("FAIL ",label)
		failures += 1

func run():
	var c = root.get_node("LobbyClient")
	var s = root.get_node("Session")
	var cfg = s.default_config("RX_79_G_WithBackpack","kit_2")
	var formation = [cfg,cfg,cfg,cfg]
	c.battle = {"id":67,"authority":1,"members":[{"id":1,"team":0,"name":"Host","formation":formation},{"id":2,"team":1,"name":"Owner","formation":formation}],"room":{"map":"DENSE_FOREST","duration":180},"capacity":2,"seed":1}
	var worlds := []
	for peer in [1,2]:
		c.peer_id=peer
		load("res://scripts/network/online_battle.gd").configure_session()
		var world = load("res://scripts/battle_world.gd").new()
		root.add_child(world)
		worlds.append(world)
		world.set_physics_process(false)
		world.set_process(false)
		world.network.set_physics_process(false)
		world.network.phase="playing"
		for unit in world.actors:
			unit.set_deployment_pending(false)
			unit.entry_remaining=0
	var host = worlds[0]
	var guest = worlds[1]
	var actor = host.actors[1]
	actor.configure(cfg)
	var cues := []
	for world in worlds:
		world.combat_event.connect(func(unit,event,detail):
			if unit.actor_id==actor.actor_id and event=="systemStart": cues.append(detail))
	actor.hp = actor.attributes.hp*0.4
	actor.invulnerable=0
	actor.broken_parts.leftLeg=true
	actor.parts.refresh(actor)
	var first = host.network.make_snapshot()
	first.seq=30
	guest.network.apply_snapshot(first.duplicate(true))
	var a = guest.player
	for unit in [a,actor]:
		unit.visible=true
		unit.presentation_active=true
		unit.set_fog(false,1.0,true)
	var pre = guest.network.owners.capture(a)
	a.order_system=true
	a.abilities.step(1.0)
	a.order_system=false
	check(a.model.unit.id=="RX_79_G","predicted purge")
	var delta = load("res://scripts/network/owner_delta.gd")
	var encoder = delta.new()
	var decoder = delta.new()
	var state = decoder.decode(encoder.encode_input(guest.network.owners.capture(a),1,true))
	first.seq=31
	guest.network.apply_snapshot(first.duplicate(true))
	check(a.model.unit.id=="RX_79_G" and a.weapon_ids.size()==a.ammo.size(),"late old hull snapshot")
	c.peer_id=1
	var invalid:Dictionary=state.duplicate(true)
	invalid.motor[0]="invalid"
	host.network.owners.accept(actor,invalid)
	check(not actor.model.has("purge_source") and actor.hp==actor.attributes.hp*0.4,"invalid sample rejected before healing")
	host.network.owners.accept(actor,state)
	check(actor.model.unit.id=="RX_79_G" and actor.model.kit=="beam_rifle","host accepted new kit")
	check(actor.hp==actor.attributes.hp*0.65,"single recovery")
	var healed=actor.hp
	host.network.owners.accept(actor,state)
	host.network.owners.accept(actor,pre)
	check(actor.hp==healed and actor.config.get("authored_form","")=="armor_purge","duplicate and stale input")
	c.peer_id=2
	var snap=host.network.make_snapshot()
	snap.seq=32
	guest.network.apply_snapshot(snap)
	check(a.hp==actor.hp and a.broken_parts.has("leftLeg") and a.ammo==actor.ammo,"state converges")
	check(cues.size()==2 and cues[1].get("releaseSound")==cues[0].get("releaseSound"),"one audio cue per peer including prediction")
	for world in worlds:
		var fx=world.part_debris.releases
		check(fx!=null and fx.bursts.size()==1,"one release burst per peer")
	a.abilities.step(2)
	var next=decoder.decode(encoder.encode_input(guest.network.owners.capture(a),2,false))
	c.peer_id=1
	host.network.owners.accept(actor,next)
	check(actor.abilities.active.is_empty() and actor.model.unit.id=="RX_79_G","permanent after animation")
	var guest_target=guest.actors[0]
	host.player.configure(s.default_config("MTank"))
	host.player.order_transform=true
	host.player.abilities.step(1)
	c.peer_id=2
	snap=host.network.make_snapshot()
	snap.seq=33
	guest.network.apply_snapshot(snap)
	check(guest_target.motor.airborne_vehicle and guest_target.weapon_ids==["ZN_MTank_Cannon"],"observer receives detached turret")
	c.peer_id=1
	actor.configure(s.default_config("RX_79_BD_1"))
	actor.entry_remaining=0
	actor.order_system=true
	actor.abilities.step(1.05)
	check(actor.abilities.active.get("id")=="EXAM","host starts EXAM")
	var stale=host.network.owners.capture(actor)
	c.peer_id=2
	snap=host.network.make_snapshot()
	snap.seq=34
	guest.network.apply_snapshot(snap)
	check(a.abilities.active.get("id")=="EXAM","guest observes EXAM")
	c.peer_id=1
	actor.parts.break_part(actor,"head")
	stale.revision=host.network.owners.revision(actor)
	host.network.owners.accept(actor,stale)
	check(actor.abilities.active.is_empty() and actor.broken_parts.has("head"),"expired EXAM cannot be restored by stale owner")
	c.peer_id=2
	snap=host.network.make_snapshot()
	snap.seq=35
	guest.network.apply_snapshot(snap)
	check(a.abilities.active.is_empty() and a.broken_parts.has("head"),"head loss disables EXAM for guest")
	# Predict with a broken arm, delay the last old-hull snapshot, then send
	# the first owner update only after the ejection animation has finished.
	c.peer_id=1
	actor.configure(s.default_config("RX_78_2"))
	actor.set_deployment_pending(false)
	actor.entry_remaining=0
	actor.hp=800
	actor.broken_parts.leftArm=true
	actor.parts.refresh(actor)
	host.network.owners.spawned(actor)
	snap=host.network.make_snapshot()
	snap.seq=36
	c.peer_id=2
	guest.network.apply_snapshot(snap.duplicate(true))
	check(a.model.unit.id=="RX_78_2" and a.broken_parts.has("leftArm"),"owner starts in damaged RX-78")
	for w in worlds:
		w.part_debris.clear()
	for unit in [a,actor]:
		unit.visible=true
		unit.presentation_active=true
		unit.set_fog(false,1.0,true)
	var before=guest.network.owners.capture(a)
	a.order_transform=true
	a.abilities.step(1)
	a.order_transform=false
	a.abilities.step(0.4)
	check(a.model.unit.id=="FF_X7" and a.broken_parts.is_empty() and a.hp==a.attributes.hp,"owner predicts core fighter")
	snap.seq=37
	guest.network.apply_snapshot(snap.duplicate(true))
	check(a.model.unit.id=="FF_X7" and a.broken_parts.is_empty() and a.hp==a.attributes.hp,"old damage snapshot ignored")
	var departed=decoder.decode(encoder.encode_input(guest.network.owners.capture(a),3,true))
	c.peer_id=1
	host.network.owners.accept(actor,departed)
	check(actor.model.unit.id=="FF_X7" and actor.hp==actor.attributes.hp and actor.broken_parts.is_empty(),"late ejection sample on host")
	actor.hp-=500
	var after_damage=actor.hp
	host.network.owners.accept(actor,departed)
	host.network.owners.accept(actor,before)
	check(actor.hp==after_damage and actor.model.unit.id=="FF_X7","no duplicate recovery or reverse")
	snap=host.network.make_snapshot()
	snap.seq=38
	c.peer_id=2
	guest.network.apply_snapshot(snap)
	check(a.hp==actor.hp and a.ammo==actor.ammo and a.motor.airborne_vehicle,"owner ejection convergence")
	for w in worlds:
		var fx=w.part_debris.releases
		check(fx!=null and fx.bursts.size()==1 and not fx.bursts[0].centers.is_empty(),"only one blast per peer")
		check(w.part_debris.pieces.is_empty(),"no ejection debris per peer")
	print("PURGE NETWORK ",failures," failures")
	for world in worlds:world.queue_free()
	c.battle={}
	await process_frame
	quit(int(failures>0))
