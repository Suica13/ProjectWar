extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func run():
 var lobby=root.get_node("LobbyClient")
 var session=root.get_node("Session")
 var config=session.default_config("RX_77_2","kit_2")
 var formation=[config,config,config,config]
 lobby.battle={"id":901,"authority":1,"members":[{"id":1,"team":0,"name":"Host","formation":formation},{"id":2,"team":1,"name":"Guest","formation":formation}],"room":{"map":"DENSE_FOREST","duration":180},"capacity":2,"seed":1}
 lobby.peer_id=1;load("res://scripts/network/online_battle.gd").configure_session()
 var host=load("res://scripts/battle_world.gd").new();root.add_child(host);host.set_physics_process(false);host.network.set_physics_process(false);host.network.phase="playing";host.suspended=false
 lobby.peer_id=2;load("res://scripts/network/online_battle.gd").configure_session()
 var guest=load("res://scripts/battle_world.gd").new();root.add_child(guest);guest.set_physics_process(false);guest.set_process(false);guest.network.set_physics_process(false);guest.network.phase="playing";guest.suspended=false;guest.network.owners.initialized=true
 var shooter=guest.player;var victim=guest.actors[0]
 shooter.set_deployment_pending(false);victim.set_deployment_pending(false)
 shooter.position=Vector2(1000,1000);victim.position=Vector2(1400,1000)
 shooter.entry_remaining=0;victim.entry_remaining=0;victim.hp=victim.attributes.hp;victim.invulnerable=0
 guest.network.interest_ids={0:true,1:true}
 var remote=host.actors[1]
 var target=host.actors[0]
 var origin:=Vector2(1000,1000)
 var point:=origin+Vector2(1600,0)
 remote.set_deployment_pending(false)
 target.set_deployment_pending(false)
 remote.entry_remaining=0
 target.entry_remaining=0
 target.hp=target.attributes.hp
 target.invulnerable=0
 remote.position=origin
 target.position=point
 host.spatial.rebuild(host.actors)
 var hp:float=target.hp
 var slot:int=shooter.weapon_ids.find("Common_MortarDouble")
 check(slot>=0,"mortar available")
 if slot<0: quit(1);return
 var mortar:Dictionary=shooter.weapon_data(slot).duplicate(true)
 mortar.runtime_ground_target=point
 mortar.mortar.radius=0
 var eng=host.engineering
 var site_id:=str(eng.FIRST_ID+1)
 eng.spawn_site(site_id,"aa_a",target.team,point+Vector2(0,300))
 var b:Dictionary=eng.sites[site_id]
 b.hp=b.max_hp
 eng.commission(b)
 var codec=load("res://scripts/network/battle_codec.gd")
 for shield in [true,false]:
  if not shield:eng.reset()
  lobby.peer_id=2
  guest.network.owners.shot(shooter,origin,Vector2.RIGHT,mortar)
  var event=codec.unpack(codec.pack(guest.network.owners.capture(shooter)))
  lobby.peer_id=1
  check(event.events.back()[1][3].get("runtime_ground_target")==point,"codec preserves aim point")
  host.network.owners.accept(remote,event)
  check(host.projectiles.size()==1,"guest shot accepted once")
  if host.projectiles.is_empty():quit(1);return
  check(host.projectiles[0].destination.is_equal_approx(point),"host receives guest landing point")
  var dt:float=host.projectiles[0].flight/60.0
  for i in 62:host.projectile_system.step(dt)
  check(host.projectiles.is_empty(),"host consumed projectile")
  check(host.network.owners.shot_records.is_empty(),"no client damage replay")
  if shield:check(target.hp==hp and host.ground_defense.intercept_streaks.size()==1,"defense intercepts guest mortar")
  else:check(target.hp<hp,"unprotected target receives guest mortar")
  lobby.peer_id=2
  for i in 62:guest.projectile_system.step(dt)
  check(not guest.network.owners.outbox.any(func(row):return row[1][0]=="hit"),"no predicted hit report")
 var idx:int=shooter.weapon_ids.find("Common_DoubleCannon")
 shooter.secondary_slot=idx
 for arc in [false,true]:
  check(shooter.arsenal.cycle_mode(idx),"guest toggles")
  guest.network.owners.shot(shooter,origin,Vector2.RIGHT,shooter.weapon_data(idx))
  var packet=codec.unpack(codec.pack(guest.network.owners.capture(shooter)))
  lobby.peer_id=1
  host.network.owners.accept(remote,packet)
  check(host.projectiles.size()==1 and host.projectiles[0].ground==arc,"host executes selected cannon mode")
  host.projectiles.clear()
  lobby.peer_id=2
 host.queue_free();guest.queue_free();lobby.battle={};await process_frame
 print("NETWORK INTERCEPTOR failures=",failures)
 quit(failures)
