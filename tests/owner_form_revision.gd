extends SceneTree
const Codec = preload("res://scripts/network/battle_codec.gd")
var failures := 0
var seq := 30
var c
var host
var guest
func _initialize(): call_deferred("run")
func check(ok: bool, label: String):
	if not ok:
		print("FAIL ",label)
		failures += 1
func deliver(snap):
	c.peer_id=2
	seq+=1
	snap.seq=seq
	guest.network.apply_snapshot(snap.duplicate(true))
func run():
	c=root.get_node("LobbyClient")
	var s=root.get_node("Session")
	var cfg=s.default_config("RX_79_BD_1","kit_0")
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
	host=worlds[0]
	guest=worlds[1]
	var catalog=root.get_node("Catalog")
	var cases=[]
	for entry in catalog.entries:
		for kit in entry.kits:
			var loadout=s.default_config(entry.id,kit.id)
			for ability in catalog.model(loadout).unit.get("abilities",[]):
				if ability.type in ["overdrive","transform"]:
					cases.append([loadout,entry.id+"/"+kit.id,ability.id if ability.type=="overdrive" else ""])
	check(cases.any(func(sample):return sample[1]=="RX_79_BD_1/kit_0"),"includes EXAM")
	for compact in [true,false]:
		guest.network.compact_inputs=compact
		for sample in cases:verify(sample[0],sample[1],sample[2])
	print("OWNER FORMS ",cases.size()," kits x 2 encodings, ",failures," failures")
	for w in worlds:w.queue_free()
	c.battle={}
	await process_frame
	quit(int(failures>0))

func send_input():
	c.peer_id=2
	guest.network.sequence+=1
	var data=guest.network.input_packet({},Rect2(0,0,1200,720))
	var wire=Codec.pack_bytes(data)
	check(wire.size()>0 and wire.size()<1400,"small input without full ability definition "+str(wire.size()))
	c.peer_id=1
	host.network.receive({"type":"battle_input","peer":2,"data":wire})
	c.peer_id=2

func verify_system(actor, before, system, label, enabled):
	var rate := (1.35 if system=="EXAM" else 1.25) if enabled else 1.0
	var bonus := 25 if enabled else 0
	check(actor.abilities.attack_bonus("shooting") == bonus and actor.abilities.attack_bonus("melee") == bonus,label+" attack bonus")
	var spec: Dictionary = actor.abilities.active
	check(spec.get("boostSpeedBonus",0) == (50 if enabled else 0) and spec.get("boostRecoveryMultiplier",1.0) == (1.25 if enabled else 1.0),label+" boost bonuses")
	for key in ["stats","mobility","attackBonuses","defenses","shield"]:
		check(actor.model.unit.get(key)==before.unit.get(key),label+" unchanged "+key)
	var dual: bool = enabled and not before.unit.get("wip",false) and (str(before.unit.id).begins_with("RX_79_BD_") or before.unit.id=="RX_80PR")
	for group in ["main_slots","secondary_slots"]:
		var expected:Array=before[group].duplicate()
		if dual and group=="main_slots":
			expected[0]=before.weapons.find_custom(func(w):return w.id=="EF_BeamSaber_Double_AALDF")
		check(actor.model[group]==expected,label+" equipped "+group)
		for slot in actor.model[group]:
			var source:Dictionary=before.weapons[slot]
			var w:Dictionary=actor.weapon_data(slot)
			check(source.id==w.id,label+" original "+source.id)
			if w.get("combos",[]).is_empty():
				check(is_equal_approx(actor.arsenal.plans[slot].shooting_speed,source.get("shootingSpeed",1.0)*rate),label+" firing speed "+source.id)
			else:
				check(is_equal_approx(w.meleeSpeed,source.get("meleeSpeed",1.0)*rate),label+" melee speed "+source.id)
	if label.begins_with("RX_79_BD_") and not label.begins_with("RX_79_BD_1/kit_0"):
		var main=actor.model.main_slots.map(func(slot):return actor.weapon_data(slot).id)
		var aux=actor.model.secondary_slots.map(func(slot):return actor.weapon_data(slot).id)
		check(main==["EF_BeamSaber_Double_AALDF" if dual else "EF_BeamSaber_AF_A","EF_GroundTypeBeamRifle_Blue","EF_RX_79_BD_ChestMG"],label+" BD1 main "+str(main))
		check(aux==["EF_RX_79_BD_ChestMS_Line","Common_DoubleVulcan_MS"],label+" BD1 secondary "+str(aux))
		for layer in ["EF_BeamSaber_AF","EF_GroundTypeBeamRifle_Blue","EF_GroundTypeBeamRifle_Blue_NotUsing"]:
			check(actor.model.unit.layers.any(func(l):return l.name==layer),label+" present "+layer)

func verify(cfg,id,system):
	c.peer_id=1
	var h=host.actors[1]
	h.configure(cfg)
	h.hp=h.attributes.hp*0.5
	h.set_deployment_pending(false)
	h.entry_remaining=0
	host.network.owners.spawned(h)
	var before=host.network.make_snapshot()
	deliver(before)
	var a=guest.player
	var base=a.weapon_ids.duplicate()
	var original=a.model
	guest.network.sequence=10*(1+int(guest.network.sequence/10.0))-1
	send_input()
	if system!="":
		a.secondary_slot=a.model.secondary_slots.back() if not a.model.secondary_slots.is_empty() else -1
		var selected_sub:int=a.secondary_slot
		a.arsenal.heats[a.slot]=31.0
		a.ammo[a.slot]=maxi(0,a.ammo[a.slot]-1)
		var stock=a.ammo.duplicate()
		guest._apply_command(a,{"system":true})
		for tick in 66:a.abilities.step(1.0/60)
		guest._apply_command(a,{})
		check(a.abilities.active.get("id","")==system and a.abilities.remaining>0,id+" started")
		check(a.ammo==stock and a.arsenal.heats[a.slot]==31.0,id+" preserved ammo and heat")
		check(a.secondary_slot==selected_sub,id+" selected secondary retained")
		verify_system(a,original,system,id+" guest",true)
	else:
		guest._apply_command(a,{"transform":true})
		a.abilities.step(0.1)
		guest._apply_command(a,{})
		check(a.abilities.transformed,id+" transformed")
	var target=a.model
	var ids=a.weapon_ids.duplicate()
	var rig_before=h.model
	var invalid=guest.network.owners.capture(a)
	invalid.motion[guest.network.owners.MOTION.find("ammo")].pop_back()
	c.peer_id=1
	host.network.owners.accept(h,invalid)
	check(is_same(rig_before,h.model) and h.weapon_ids==base and h.abilities.active.is_empty() and not h.abilities.transformed,id+" invalid sample rejected")
	deliver(before)
	check(is_same(target,a.model) and a.weapon_ids==ids and a.ammo.size()==ids.size(),id+" previous snapshot did not rewind model")
	check(a.abilities.active.get("id","")==system and a.abilities.transformed==(system==""),id+" previous snapshot did not cancel")
	a.arsenal.weapon_ready[a.slot]=0.37
	send_input()
	c.peer_id=1
	check(is_equal_approx(h.arsenal.weapon_ready[h.slot],0.37),id+" incoming cooldown survives rig rebuild")
	if system!="":
		check(h.hp>h.attributes.hp*0.5,id+" start heal applied by host")
		verify_system(h,original,system,id+" host",true)
	host.network.owners.step_remote(h,0.05)
	check(h.abilities.active.get("id","")==system and h.abilities.transformed==(system==""),id+" host accepted")
	check(h.weapon_ids==ids and h.ammo.size()==ids.size(),id+" host loadout")
	var echo=host.network.make_snapshot()
	deliver(echo)
	a.abilities.step(1.2)
	var health=h.hp
	send_input()
	check(h.hp==health,id+" repeated inputs do not heal twice")
	check(a.abilities.remaining>0 if system!="" else a.abilities.transformed,id+" still active")
	if system!="":
		a.abilities.update_system(a.abilities.remaining+0.01)
	else:
		a.order_transform=true
		a.abilities.step(1.1)
		a.order_transform=false
	check(a.abilities.active.is_empty() and not a.abilities.transformed,id+" released")
	var restored=a.model
	deliver(echo)
	check(is_same(restored,a.model) and a.weapon_ids==base and a.ammo.size()==base.size(),id+" late active snapshot did not reactivate")
	send_input()
	check(h.weapon_ids==base and h.abilities.active.is_empty() and not h.abilities.transformed,id+" return to base")
	if system!="":
		verify_system(a,original,system,id+" ended",false)
		verify_system(h,original,system,id+" host ended",false)
		var expected:float=-1.0 if system=="EXAM" else 90.0
		check(a.abilities.cooldown==expected and h.abilities.cooldown==expected,id+" cooldown replicated")
