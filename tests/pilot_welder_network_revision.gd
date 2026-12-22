extends SceneTree
var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func run():
 var c=root.get_node("LobbyClient");var session=root.get_node("Session");var cfg=session.default_config("RGM_79")
 var formation=[cfg,cfg,cfg,cfg]
 c.battle={"id":67,"authority":1,"members":[{"id":1,"team":0,"name":"Host","formation":formation},{"id":2,"team":1,"name":"Owner","formation":formation}],"room":{"map":"DENSE_FOREST","duration":180},"capacity":2,"seed":1}
 c.peer_id=1;load("res://scripts/network/online_battle.gd").configure_session()
 var host=load("res://scripts/battle_world.gd").new();root.add_child(host);host.set_physics_process(false);host.network.set_physics_process(false)
 c.peer_id=2;load("res://scripts/network/online_battle.gd").configure_session()
 var guest=load("res://scripts/battle_world.gd").new();root.add_child(guest);guest.set_physics_process(false);guest.set_process(false);guest.network.set_physics_process(false)
 var target=host.actors[1];target.entry_remaining=0;target.invulnerable=0;target.position=Vector2(4000,3000)
 host.network.phase="playing";host.suspended=false
 for actor in host.actors:actor.set_deployment_pending(false);actor.entry_remaining=0
 var seq:=100
 var snapshot=host.network.make_snapshot();snapshot.seq=seq;guest.network.apply_snapshot(snapshot)
 var a=guest.player;a.set_deployment_pending(false);a.entry_remaining=0;a.invulnerable=0;a.collision_layer=0;a.collision_mask=0
 var grid = host.city.grid
 for x in range(4, grid.region.size.x - 3):
  var cell = Vector2i(x,10)
  if not grid.is_point_solid(cell) and not grid.is_point_solid(cell+Vector2i.RIGHT) and not grid.is_point_solid(cell+Vector2i.RIGHT*2):
   a.position = grid.get_point_position(cell)
   break
 for pilot in [target,a]:
  pilot.configure({"unit":"Pilot","kit":"standard"})
  pilot.set_deployment_pending(false)
  pilot.entry_remaining=0
  pilot.facing=0
  pilot.slot=2
  pilot.arsenal.switch_remaining=0
  pilot.visual.weapon_slot=2
  pilot.visual.update_pose(0,true)
 target.position=a.position
 host.player.position=a.shot_origin("Pilot_Welder")+Vector2(54,0)
 host.player.invulnerable=0
 host.spatial.rebuild(host.actors)
 var hp=host.player.hp
 var confirmations=[]
 guest.combat_event.connect(func(source,key,info):
  if source==a and key=="hitConfirm":confirmations.append(info))
 host.network.events.clear()
 a.order_fire=true
 a.arsenal.step(0.02)
 check(confirmations.is_empty() and not guest.network.owners.outbox.is_empty(),"guest queues weld without predicting damage")
 var state=guest.network.owners.capture(a)
 c.peer_id=1
 host.network.owners.accept(target,state)
 check(host.player.hp==hp-10,"host resolves guest contact")
 host.network.owners.accept(target,state)
 check(host.player.hp==hp-10,"replayed pulse ignored")
 c.peer_id=2
 guest.network.apply_events(host.network.events)
 check(confirmations.size()==1 and not confirmations[0].silent,"confirmation delivered to firing guest")
 host.network.events.clear()
 host.elapsed+=1.0
 host.player.apply_weapon_hit({"type":"melee","trueDamage":2},target.position,target)
 guest.network.apply_events(host.network.events)
 check(confirmations.size()==2 and confirmations[1].silent,"melee remains silent on guest")
 quit(1 if failures else 0)
