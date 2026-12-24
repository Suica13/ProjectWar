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
 check(host.pilots.transfer(host,raider,false),"enemy dismounts")
 driver.tick(0.6)
 raider.tick(0.6)
 host.elapsed+=2
 raider.position=original+Vector2(35,0)
 check(host.pilots.boarding_target(host,raider)==abandoned,"can steal from living driver")
 check(host.pilots.transfer(host,raider,true,abandoned.actor_id),"capture before pilot death")
 check(host.pilots.boarding_target(host,driver,abandoned.actor_id)==null,"occupied hull excluded")
 guest.network.apply_snapshot(codec.unpack(codec.pack(host.network.make_snapshot())))
 check(guest.pilots.captured.has(raider.actor_id),"capture synchronized")
 check(host.gauge==gauge,"boarding has no cost")
 raider.take_damage(999999,driver.position,driver)
 check(host.gauge[driver.team]==gauge[driver.team]-cost and host.gauge[raider.team]==gauge[raider.team],"original faction pays")
 check(host.stats_for(driver).points==2*cost,"operator enemy scores even on own former machine")
 var after=host.gauge.duplicate()
 driver.take_damage(99999,host.actors[1].position,host.actors[1])
 check(host.gauge==after,"later infantry death does not debit twice")
 # Redeploy the second slot, then withdraw it without a death event.
 host.network.complete_spawn(driver,1,original)
 driver.entry_remaining=0
 check(host._begin_emergency_return(driver,host.economy.RETURN_TO_BASE),"recall authorized")
 driver.emergency_return_remaining=0
 var deadline=host.repair_deadline(driver,true)
 check(host._finish_emergency_return(driver),"withdrawal confirmed")
 guest.network.apply_snapshot(codec.unpack(codec.pack(host.network.make_snapshot())))
 check(guest.network.slot_ready[2][1]==deadline,"withdrawal repair reaches guest")
 host.network.receive({"type":"battle_deploy","peer":2,"data":codec.pack({"slot":1,"base":0})})
 check(driver.awaiting_deployment and host.economy.at_base(driver.actor_id),"server rejects repairing slot")
 host.network.receive({"type":"battle_deploy","peer":2,"data":codec.pack({"slot":2,"base":0})})
 check(not driver.awaiting_deployment and host.network.active_slots[2]==2,"unaffected slot can deploy")
 driver.drive_axes=true
 driver.order_move=Vector2.UP
 host.commands[driver.actor_id]={"drive_axes":true,"move":Vector2.RIGHT}
 host.network.release_peer(2)
 check(not driver.drive_axes and driver.order_move.is_zero_approx() and not host.commands.has(driver.actor_id),"AI takeover clears keyboard axis state")
 print("LIVE CAPTURE ",checks," failures=",failures)
 quit(failures)
