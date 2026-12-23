extends SceneTree
var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func until(predicate:Callable) -> bool:
 var end=Time.get_ticks_msec()+10000
 while not predicate.call() and Time.get_ticks_msec()<end:await process_frame
 return predicate.call()
func run():
 create_timer(40).timeout.connect(func():quit(1))
 var session=root.get_node("Session")
 session.save_path="user://loading_test.json"
 session.reset_formation()
 var menu=load("res://scenes/main_menu/menu.tscn").instantiate()
 root.add_child(menu)
 var s=load("res://server/lobby_server.gd").new();s.port=0;root.add_child(s);s.listen()
 var endpoint="127.0.0.1:"+str(s.listener.get_local_port())
 var a=root.get_node("LobbyClient");var b=load("res://scripts/network/lobby_client.gd").new();root.add_child(b)
 a.connect_server(endpoint,"A");b.connect_server(endpoint,"B")
 await until(func():return a.state=="connected" and b.state=="connected")
 a.send({"type":"create","name":"Authority","capacity":12,"map":"NEWCITY_01","authority_mode":"server","formation":root.get_node("Session").submitted_formation()})
 await until(func():return not a.room.is_empty())
 a.send({"type":"configure","settings":{"faction":false}});await until(func():return not a.room.settings.faction)
 check(a.room.authority_mode=="host","legacy server request becomes host authority")
 b.join_room(int(a.room.id));await until(func():return not b.room.is_empty())
 a.send({"type":"ai","action":"add","team":0})
 check(await until(func():return a.room.members.size()==3),"bot added")
 b.set_ready(true)
 await until(func():return a.room.members[1].ready)
 a.start_battle()
 check(await until(func():return not b.battle.is_empty() and is_instance_valid(menu.loading_screen)),"loading visible before deployment")
 var id=str(b.peer_id)
 b.loading_progress(40)
 check(await until(func():return int(a.battle.loading_progress.get(id,0))==40),"real peer progress received")
 check(await until(func():return b.battle.loading_progress.get(str(a.peer_id))==100),"host finished loading, guest pending")
 var loading=menu.loading_screen
 check(loading.rows.size()==2 and loading.rows[b.peer_id].get_meta("amount")==40,"both pilots displayed without AI")
 var screen=menu.battle_screen
 var net=screen.world.network
 var before=net.countdown
 b.send({"type":"battle_progress","peer":a.peer_id,"battle_id":b.battle.id,"progress":100})
 check(await until(func():return int(a.battle.loading_progress.get(id,0))==99),"progress cannot spoof readiness or another player")
 await create_timer(0.25).timeout
 check(net.countdown==before and net.phase=="loading" and not screen.can_process(),"simulation and countdown wait for slow client")
 b.confirm_loaded()
 check(await until(func():return b.battle.get("released",false) and not is_instance_valid(menu.loading_screen)),"barrier releases host and guest")
 check(net.phase=="overview" and screen.can_process() and not screen.deployment.is_visible_in_tree(),"overview starts after final confirmation")
 var start_x=screen.world.camera.position.x
 await create_timer(1.6).timeout
 check(screen.world.camera.position.x>start_x and screen.world.elapsed==0 and not screen.world.city.coverage.visible and net.countdown==before,"camera moves right while match and selection clocks are held")
 check(net.make_snapshot().phase=="overview" and net.intro_age>0,"authority publishes cinematic time")
 check(await until(func():return net.phase=="countdown" and not screen.overview),"host starts deployment after overview")
 check(screen.deployment.is_visible_in_tree() and screen.world.city.coverage.visible and net.countdown>before-0.5,"selection gets its full time")
 a.battle_send("battle_return")
 check(await until(func():return not is_instance_valid(menu.battle_screen)),"clean return after deployment")
 check(await until(func():return b.battle.is_empty() and b.room.state=="waiting"),"room ready for new round")
 b.set_ready(true)
 await until(func():return a.room.members[1].ready)
 a.start_battle()
 check(await until(func():return b.battle.get("loading_progress",{}).get(str(a.peer_id))==100),"new match has a fresh barrier")
 b.leave_room()
 check(await until(func():return not is_instance_valid(menu.loading_screen) and a.battle.get("released",false)),"departure of unready guest releases remaining players")
 a.battle_send("battle_return")
 await until(func():return not is_instance_valid(menu.battle_screen))
 b.disconnect_server();a.disconnect_server();b.queue_free();s.queue_free();menu.queue_free();await process_frame
 print("LOADING ",checks," checks, ",failures," failures")
 quit(1 if failures else 0)
