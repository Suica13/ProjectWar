extends "res://tests/client_melee_authority_revision.gd"

# Use the same owner delta and packed snapshot transport as the melee fixture.
func run():
 lobby=root.get_node("LobbyClient")
 session=root.get_node("Session")
 var config=session.default_config("RGM_79")
 var formation=[config,config,config,config]
 lobby.battle={"id":904,"authority":1,"members":[{"id":1,"team":0,"name":"Host","formation":formation},{"id":2,"team":1,"name":"Guest","formation":formation}],"room":{"map":"TRAINING","duration":180},"capacity":2,"seed":1}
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
 var kit=root.get_node("Catalog").entries.filter(func(e):return e.id=="RX_78_4_Bst")[0].kits[0].id
 for w in [host,guest]:
  var emitter=w.actors[1]
  emitter.configure(session.default_config("RX_78_4_Bst",kit))
  emitter.set_deployment_pending(false)
  emitter.entry_remaining=0
  emitter.position=Vector2(1830,1500)
  emitter.slot=emitter.weapon_ids.find("EF_RX_78_4_HighMegaLauncher")
  emitter.visual.weapon_slot=emitter.slot
  emitter.visual.rotation=0
  emitter.facing=0
  w.actors[0].position=emitter.position+Vector2.RIGHT*460
  emitter.order_target=w.actors[0].position
  emitter.order_aim=Vector2.RIGHT
  w.spatial.rebuild(w.actors)
 var local=guest.player
 var host_hp=host.player.hp
 var guest_hp=guest.actors[0].hp
 guest.network.compact_inputs=true
 check(local.arsenal.trigger(local.slot,true),"owner trigger")
 local.arsenal.step(0.02)
 guest.projectile_system.step(0.02)
 check(guest.projectile_system.irradiation.streams.size()==1 and guest.actors[0].hp==guest_hp,"owner predicts without applying damage")
 deliver()
 deliver()
 check(host.projectile_system.irradiation.streams.size()==1,"one host stream despite retransmission")
 check(host.network.owners.shot_records.is_empty(),"no client hit records for stream")
 host.projectile_system.step(0.02)
 check(host.player.hp==host_hp,"warning cannot damage")
 host.projectile_system.step(0.56)
 check(host.player.hp==host_hp,"no damage before arrival")
 host.projectile_system.step(0.32)
 var first=host.player.hp
 check(first<host_hp,"host first pulse")
 host.projectile_system.step(0.1)
 check(host.player.hp<first,"host next pulse")
 snapshot()
 check(guest.projectile_system.irradiation.streams.size()==1,"owner receives no duplicate beam")
 check(guest.actors[0].hp==host.player.hp,"confirmed damage snapshot")
 # Reverse the direction and verify networkShot rather than owner prediction.
 for w in [host,guest]:
  var emitter=w.actors[0]
  emitter.configure(session.default_config("RX_78_4_Bst",kit))
  emitter.set_deployment_pending(false)
  emitter.entry_remaining=0
  emitter.stun_remaining=0
  emitter.position=Vector2(2290,1500)
  emitter.slot=emitter.weapon_ids.find("EF_RX_78_4_HighMegaLauncher")
  emitter.visual.weapon_slot=emitter.slot
  emitter.facing=PI
  emitter.visual.rotation=PI
  emitter.order_target=w.actors[1].position
  emitter.order_aim=Vector2.LEFT
  w.spatial.rebuild(w.actors)
 lobby.peer_id=1
 check(host.player.arsenal.trigger(host.player.slot,true),"host trigger")
 host.player.arsenal.step(0.02)
 snapshot()
 guest.projectile_system.step(0.02)
 var foreign=guest.projectile_system.irradiation.streams.filter(func(b):return b.actor==guest.actors[0])
 check(foreign.size()==1 and foreign[0].fade==0 and foreign[0].tip.x<foreign[0].origin.x,"client sees host beam from replicated slot")
 guest.projectile_system.step(1.0)
 check(foreign.size()==1 and foreign[0].contact and guest.actors[0].visual.attack_clip=="Common_Shoot_Two_Handed_A","remote visual reaches target")
 # Big Zam shares a single shot event across all waist emitters.
 for w in [host,guest]:
  w.projectile_system.irradiation.streams.clear()
  var source=w.actors[0]
  source.configure(session.default_config("MA_08","standard"))
  source.set_deployment_pending(false)
  source.entry_remaining=0
  source.stun_remaining=0
  source.facing=PI
  source.visual.rotation=PI
  source.position=Vector2(2280,1500)
  var idx=source.weapon_ids.find("ZN_MA_08_AA_BeamCannon")
  if idx in source.model.main_slots:
   source.slot=idx
   source.visual.weapon_slot=idx
  else:source.secondary_slot=idx
  source.arsenal.reset()
  source.order_aim=Vector2.LEFT
  source.order_target=Vector2(1700,1500)
  w.spatial.rebuild(w.actors)
 lobby.peer_id=1
 var waist=host.player.weapon_ids.find("ZN_MA_08_AA_BeamCannon")
 check(host.player.arsenal.trigger(waist,true),"radial trigger")
 host.player.arsenal.step(0.02)
 snapshot()
 guest.projectile_system.step(0.02)
 var fan=guest.projectile_system.irradiation.streams
 check(fan.size()==14 and host.projectile_system.irradiation.streams.size()==14,"replicated fan of fourteen")
 if fan.size()==14:
  check(absf(angle_difference(fan[0].angle,PI+deg_to_rad(5)))<0.01 and absf(angle_difference(fan[13].angle,PI-deg_to_rad(175)))<0.01,"replicated fore and aft orientation")
 host.queue_free()
 view.queue_free()
 await process_frame
 print("T2 network failures=",failures)
 quit(int(failures>0))
