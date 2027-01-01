extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func run():
 var lobby=root.get_node("LobbyClient")
 var session=root.get_node("Session")
 var config=session.default_config("RGM_79")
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
 var weapon:Dictionary={}
 for candidate in shooter.model.weapons:
  if candidate.has("projectile") and not candidate.get("projectile",{}).get("groundTarget",false) and candidate.get("type","")!="melee" and float(candidate.get("tuning",{}).get("speed",0))>300:
   weapon=candidate.duplicate(true);break
 check(not weapon.is_empty(),"ranged projectile available")
 if weapon.is_empty():quit(1);return
 var origin:=Vector2(1080,1000)
 guest.network.owners.shot(shooter,origin,Vector2.RIGHT,weapon)
 for i in range(180):
  guest._physics_process(1.0/60.0)
  guest.network.present(1.0/60.0)
  if guest.network.owners.outbox.any(func(row):return row[1][0]=="hit"):break
 var reports=guest.network.owners.outbox.filter(func(row):return row[1][0]=="hit")
 check(reports.size()>0 and int(reports[0][1][3])==victim.actor_id,"visible enemy hit reported by shooter client")
 var remote_shooter=host.actors[1];var remote_victim=host.actors[0]
 remote_shooter.set_deployment_pending(false);remote_victim.set_deployment_pending(false)
 remote_shooter.entry_remaining=0;remote_victim.entry_remaining=0;remote_victim.invulnerable=0
 remote_shooter.position=shooter.position;remote_victim.position=victim.position
 var hp_before:float=remote_victim.hp
 var shot_only:Dictionary=guest.network.owners.capture(shooter)
 shot_only.events=shot_only.events.filter(func(row):return row[1][0]=="shot")
 var codec=load("res://scripts/network/battle_codec.gd")
 var sender=load("res://scripts/network/owner_delta.gd").new()
 var receiver=load("res://scripts/network/owner_delta.gd").new()
 lobby.peer_id=1;host.network.owners.accept(remote_shooter,receiver.decode(codec.unpack(codec.pack(sender.encode(shot_only,1,true)))))
 for i in range(30):host.projectile_system.step(1.0/60.0)
 check(remote_victim.hp==hp_before,"delayed authority projectile cannot override client hit result")
 remote_victim.position+=Vector2(130,0)
 host.network.owners.revisions[remote_shooter.actor_id]=1
 host.network.owners.accept(remote_shooter,receiver.decode(codec.unpack(codec.pack(sender.encode(guest.network.owners.capture(shooter),2,false)))))
 check(remote_victim.hp<hp_before,"delayed hit survives target movement and a stale shooter motion revision")
 var hp_after:float=remote_victim.hp
 host.network.owners.accept(remote_shooter,guest.network.owners.capture(shooter))
 check(remote_victim.hp==hp_after,"replayed hit report never doubles damage")
 host.projectile_system.step(0.1)
 check(remote_victim.hp==hp_after,"authority projectile never doubles client-confirmed hit")
 remote_victim.hp=remote_victim.attributes.hp;remote_victim.invulnerable=0
 remote_shooter.hp=0
 lobby.peer_id=2
 guest.network.owners.shot(shooter,origin,Vector2.RIGHT,weapon)
 for i in range(180):
  guest._physics_process(1.0/60.0)
  guest.network.present(1.0/60.0)
  if guest.network.owners.outbox.filter(func(row):return row[1][0]=="hit").size()>1:break
 var before_trade:float=remote_victim.hp
 lobby.peer_id=1
 host.network.owners.accept(remote_shooter,guest.network.owners.capture(shooter))
 check(remote_victim.hp<before_trade,"shot fired before the shooter dies still resolves")
 # Ordered penetration contacts remain independently replay-safe on the authority.
 remote_shooter.hp=10000;remote_victim.hp=100000;remote_victim.shield_hp=0;remote_victim.invulnerable=0;remote_victim.model=remote_victim.model.duplicate(true);remote_victim.model.unit.defenses={}
 var piercing={"id":"NetworkPiercingTest","type":"shell","damageComponents":{"shell":1000.0},"projectile":{},"tuning":{"range":2000,"lifetime":2},"penetrationCount":3,"penetrationFalloff":0.5,"hitEffect":""}
 var key=str(remote_shooter.actor_id)+":"+str(host.network.owners.epoch(remote_shooter))+":777"
 host.network.owners.shot_records[key]={"weapon":piercing,"origin":origin,"direction":Vector2.RIGHT,"started":Time.get_ticks_msec(),"used":{}}
 var previous=remote_victim.hp;var first_damage=0.0
 for ordinal in range(3):
  host.network.owners._accept_hit(remote_shooter,["hit",777,0,remote_victim.actor_id,remote_victim.position,false,ordinal])
  var dealt=previous-remote_victim.hp
  if ordinal==0:first_damage=dealt
  # UnitHealth rounds once per contact, after applying the cumulative factor.
  check(dealt>0 and dealt==roundf(first_damage*pow(0.5,ordinal)),"network penetration contact "+str(ordinal)+" uses cumulative falloff")
  previous=remote_victim.hp
  host.network.owners._accept_hit(remote_shooter,["hit",777,0,remote_victim.actor_id,remote_victim.position,false,ordinal])
  check(remote_victim.hp==previous,"network penetration replay ignored "+str(ordinal))
 # A former player's seat is handed to a bot, then to a new peer. The seat
 # keeps its actor id, but the replacement owner's event stream starts at 1.
 var id:int=remote_shooter.actor_id
 remote_shooter.hp=remote_shooter.attributes.hp
 host.network.owners.seen_events[id]=4200
 host.network.release_peer(2)
 host.network.restore_peer(2)
 var update=host.network.make_snapshot()
 lobby.peer_id=2
 guest.network.owners.local_events=0
 guest.network.owners.initialized=false
 guest.network.owners.outbox.clear()
 guest.network.apply_snapshot(update)
 check(guest.network.owners.local_events==4200,"fresh reconnect resumes acknowledged shot ids")
 lobby.peer_id=1
 host.network.release_peer(2)
 var replacement={"id":3,"name":"Replacement","team":1,"formation":formation,"relief":true}
 lobby.battle.members[1]=replacement
 host.network._sync_reinforcements()
 check(remote_shooter.owner_peer==3 and remote_shooter.awaiting_deployment,"new peer takes released bot seat")
 host.network.complete_spawn(remote_shooter,0,Vector2(1000,1000))
 remote_shooter.entry_remaining=0
 check(not remote_shooter.awaiting_deployment and host.network.owners.epoch(remote_shooter)>0,"replacement deployed")
 var first:Dictionary=host.network.owners.capture(remote_shooter)
 first.events=[[1,["shot",origin,Vector2.RIGHT,weapon,-1]],[2,["hit",1,0,0,remote_victim.position,false,0]]]
 var prior=first.duplicate(true)
 prior.epoch-=1
 prior.events[0][0]=9900
 host.network.owners.accept(remote_shooter,prior)
 for is_bot in [false,true]:
  remote_victim.owner_peer=0 if is_bot else 1
  remote_victim.is_player=not is_bot
  var hp_start:float=remote_victim.hp
  host.network.owners.accept(remote_shooter,first)
  var hp_end:float=remote_victim.hp
  check(hp_end<hp_start,"replacement damages %s immediately"%("AI" if is_bot else "player"))
  host.network.owners.accept(remote_shooter,first)
  check(remote_victim.hp==hp_end,"duplicate remains harmless after seat handoff")
  first.events[0][0]+=2
  first.events[1][0]+=2
  first.events[1][1][1]+=2
 host.queue_free();guest.queue_free();lobby.battle={};await process_frame
 print("CLIENT HIT AUTHORITY failures=",failures);quit(failures)
