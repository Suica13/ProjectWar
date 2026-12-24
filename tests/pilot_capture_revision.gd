extends SceneTree
var checks:=0
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 create_timer(20).timeout.connect(func():quit(1))
 var client=root.get_node("LobbyClient");var session=root.get_node("Session")
 var config=session.default_config("MS_06F")
 var roster=[{"id":1,"team":0,"name":"Host","formation":[config,config,config,config]},{"id":-1,"team":0,"name":"AI A","bot":true},{"id":2,"team":1,"name":"Guest","formation":[config,config,config,config]},{"id":-2,"team":1,"name":"AI B","bot":true}]
 client.battle={"id":42,"authority":1,"members":roster,"room":{"map":"DENSE_FOREST","duration":180},"capacity":4,"seed":123}
 client.peer_id=1
 load("res://scripts/network/online_battle.gd").configure_session()
 var host=load("res://scripts/battle_world.gd").new();root.add_child(host);host.set_physics_process(false);host.network.set_physics_process(false)
 client.peer_id=2
 load("res://scripts/network/online_battle.gd").configure_session()
 var guest=load("res://scripts/battle_world.gd").new();root.add_child(guest);guest.network.set_physics_process(false)
 host.network.phase="playing";host.suspended=false
 check(host.is_authority and not guest.is_authority,"only designated simulation is authoritative")
 var driver=host.actors[2]
 for a in host.actors:
  a.position=a.initial_position
  a.set_deployment_pending(false)
  a.invulnerable=0
  a.entry_remaining=0
 var codec=load("res://scripts/network/battle_codec.gd")
 guest.network.apply_snapshot(codec.unpack(codec.pack(host.network.make_snapshot())))
 guest.set_physics_process(false)
 var raider=host.player
 var cost=session.loadout_cost(driver.config)
 var gauge=host.gauge.duplicate()
 var original=driver.position
 host.elapsed=4
 check(host.pilots.transfer(host,driver,false),"driver exits")
 var abandoned=host.pilots.hulls[driver.actor_id]
 abandoned.hp-=1234
 var remaining=abandoned.hp
 check(host.pilots.transfer(host,raider,false),"enemy dismounts")
 driver.tick(0.6)
 raider.tick(0.6)
 host.elapsed+=2
 raider.position=original+Vector2(35,0)
 check(host.pilots.boarding_target(host,raider)==abandoned,"can steal from living driver")
 var fx=host.propulsion_fx
 driver.presentation_active=true
 driver.visual.boosting=true
 driver.boosting=true
 fx.jet_tick=-1
 fx._process(0)
 check(fx.pilot_jets.visible_instance_count==1 and fx.get_node("PilotJets").z_index<0,"one jet behind pilot")
 driver.take_damage(9999,raider.position,raider)
 var expiry=host.elapsed+cost/5.0
 check(host.gauge[driver.team]==gauge[driver.team]-cost,"driver death drains full machine COST")
 check(host.stats_for(raider).points==2*cost and host.stats_for(raider).kills==1,"kill worth deployed machine")
 check(host.network.slot_ready[2][host.network.active_slots[2]]==expiry,"repair starts immediately")
 check(abandoned.hp==remaining and not abandoned.awaiting_deployment,"abandoned hull stays damaged")
 guest.network.apply_snapshot(codec.unpack(codec.pack(host.network.make_snapshot())))
 check(guest.network.slot_ready[2][guest.network.active_slots[2]]==expiry and guest.pilots.abandoned.has(abandoned.actor_id),"guest sees repair and abandoned hull")
 # Original owner can deploy another slot and exit without destroying or moving the old hull.
 var landing=host.pilots.exit_point(host,host.actors[3])
 host.network.complete_spawn(driver,1,landing)
 check(not driver.on_foot() and driver.hp>0,"redeploy second slot")
 if driver.on_foot(): quit(1);return
 driver.entry_remaining=0
 driver.invulnerable=0
 host.elapsed+=2
 check(host.pilots.transfer(host,driver,false),"owner exits another machine")
 if not host.pilots.hulls.has(driver.actor_id): quit(1);return
 check(host.pilots.hulls[driver.actor_id]!=abandoned and abandoned.position==original,"separate hull per sortie")
 guest.network.apply_snapshot(codec.unpack(codec.pack(host.network.make_snapshot())))
 check(guest.actors.size()==host.actors.size() and guest.pilots.hulls[driver.actor_id].actor_id==host.pilots.hulls[driver.actor_id].actor_id,"multiple hulls synchronize")
 check(host.pilots.transfer(host,raider,true),"enemy boards abandoned machine")
 check(raider.position==original and raider.hp==remaining and raider.team!=driver.team,"captured machine retains damage and switches sides")
 guest.network.apply_snapshot(codec.unpack(codec.pack(host.network.make_snapshot())))
 check(guest.pilots.captured.has(raider.actor_id) and guest.actors[abandoned.actor_id].awaiting_deployment,"guest sees capture")
 var before=host.gauge.duplicate()
 raider.take_damage(999999,driver.position,driver)
 check(host.gauge==before,"destroying captured machine cannot debit either team")
 var empty=host.pilots.hulls[driver.actor_id]
 driver.tick(0.6)
 driver.take_damage(999999,host.actors[1].position,host.actors[1])
 before=host.gauge.duplicate()
 var points=host.stats_for(host.actors[1]).points
 empty.take_damage(999999,host.actors[1].position,host.actors[1])
 check(host.gauge==before and host.stats_for(host.actors[1]).points>points,"empty machine scores separately without a second debit")
 print("SALVAGE ",checks," failures=",failures)
 quit(failures)
