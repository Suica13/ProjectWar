extends SceneTree
var failures:=0
var receipts: Array=[]
var closes:=0

func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func until(predicate:Callable) -> bool:
 var end=Time.get_ticks_msec()+12000
 while not predicate.call() and Time.get_ticks_msec()<end:await process_frame
 return predicate.call()
func packet(p):
 if p.type!="battle_events":return
 var data=preload("res://scripts/network/battle_codec.gd").unpack(p.data)
 if data.has("result"):receipts.append(data.result)
func status(page,team):
 return page.team_column(team).get_node("Seats/Seat0/Margin/Row/Info/StatusRow/Status")
func run():
 create_timer(75).timeout.connect(func():quit(1))
 var session=root.get_node("Session")
 session.save_path="user://individual_results_test.json"
 session.reset_formation()
 var menu=load("res://scenes/main_menu/menu.tscn").instantiate()
 root.add_child(menu)
 var s=load("res://server/lobby_server.gd").new();s.port=0;root.add_child(s);s.listen()
 var endpoint="127.0.0.1:"+str(s.listener.get_local_port())
 var a=root.get_node("LobbyClient");var b=load("res://scripts/network/lobby_client.gd").new();root.add_child(b)
 b.battle_packet.connect(packet)
 b.battle_closed.connect(func(_reason):closes+=1)
 a.connect_server(endpoint,"A");b.connect_server(endpoint,"B")
 check(await until(func():return a.state=="connected" and b.state=="connected"),"two connections")
 a.create_room("Settlement",18)
 await until(func():return not a.room.is_empty())
 a.send({"type":"configure","settings":{"faction":false}})
 await until(func():return not a.room.settings.faction)
 b.join_room(int(a.room.id));await until(func():return not b.room.is_empty())
 a.send({"type":"ai","action":"add","team":0})
 await until(func():return a.room.members.size()==3)
 b.set_ready(true)
 await until(func():return a.room.members[1].ready)
 a.start_battle()
 await until(func():return not b.battle.is_empty())
 b.confirm_loaded()
 check(await until(func():return a.battle.get("released",false) and not is_instance_valid(menu.loading_screen)),"barrier released")
 var first=a.battle.id
 var screen=menu.battle_screen
 screen.world.finish_match()
 check(screen.result_shown,"authority shows result")
 screen._return_to_room()
 check(await until(func():return not is_instance_valid(menu.battle_screen) and receipts.size()==1 and a.room.members[1].get("settling",false)),"fast host exit still delivers final result")
 check(closes==0 and not b.battle.is_empty() and a.battle.is_empty(),"only host returned")
 check(a.room.members[2].ready and not a.room.members[2].get("settling",false),"AI remains ready")
 var page=load("res://scenes/main_menu/pages/lobby/room.tscn").instantiate();page.online_mode=true;root.add_child(page)
 await process_frame
 check(status(page,1).text=="结算中" and status(page,1).modulate==Color("ffd447"),"guest result status is yellow")
 check(page.get_node("Actions/Start").disabled,"host waits for guest")
 b.set_ready(true);a.start_battle()
 await create_timer(0.25).timeout
 check(not a.room.members[1].ready and a.battle.is_empty(),"cannot ready or force next match while reviewing")
 b.battle_send("battle_return");b.battle_send("battle_return")
 check(await until(func():return b.battle.is_empty() and status(page,1).text=="未准备"),"guest returns to unready")
 check(closes==1 and a.room.members.size()==3,"duplicate return is harmless")
 b.set_ready(true)
 await until(func():return a.room.members[1].ready)
 page.queue_free()
 a.start_battle()
 check(await until(func():return not b.battle.is_empty() and b.battle.id!=first),"next match starts")
 b.confirm_loaded()
 await until(func():return a.battle.get("released",false) and not is_instance_valid(menu.loading_screen))
 a.send({"type":"battle_return","battle_id":first})
 await create_timer(0.15).timeout
 check(not a.battle.is_empty() and not b.battle.is_empty(),"previous return cannot abort next match")
 screen=menu.battle_screen
 screen.world.finish_match()
 await until(func():return receipts.size()==2)
 b.battle_send("battle_return")
 check(await until(func():return b.battle.is_empty() and b.room.members[0].get("settling",false)),"guest returns before host")
 check(screen.result_shown and is_instance_valid(menu.battle_screen) and not a.battle.is_empty(),"host still reviewing")
 page=load("res://scenes/main_menu/pages/lobby/room.tscn").instantiate();page.online_mode=true;root.add_child(page)
 await process_frame
 check(status(page,0).text=="结算中" and status(page,0).modulate==Color("ffd447"),"settling takes precedence over host badge")
 page.queue_free()
 b.set_ready(true)
 await until(func():return a.room.members[1].ready)
 screen._return_to_room()
 check(await until(func():return a.battle.is_empty() and not b.room.members[0].get("settling",false)),"last player returns independently")
 check(b.room.members[1].ready,"early ready state survives last return")
 # Swap authority and exercise the actual guest result UI with a real end packet.
 var rid=int(b.room.id)
 a.leave_room()
 await until(func():return a.room.is_empty() and int(b.room.host)==b.peer_id)
 a.join_room(rid)
 await until(func():return not a.room.is_empty())
 a.set_ready(true)
 await until(func():return b.room.members.any(func(m):return m.id==a.peer_id and m.ready))
 b.start_battle()
 await until(func():return not b.battle.is_empty())
 b.confirm_loaded()
 check(await until(func():return b.battle.get("released",false) and is_instance_valid(menu.battle_screen) and not is_instance_valid(menu.loading_screen)),"local client joined as guest")
 screen=menu.battle_screen
 b.battle_send("battle_end",{"result":receipts[0],"events":[]})
 b.battle_send("battle_return")
 check(await until(func():return screen.result_shown and b.battle.is_empty()),"guest receives results after immediate host return")
 var result_ui=screen.hud.get_node("BattleResult")
 check(screen.world.ended and not a.battle.is_empty() and result_ui.result==receipts[0],"guest has complete standings and budget")
 a.wire.close()
 check(await until(func():return a.state=="reconnecting"),"guest disconnects during settlement")
 check(await until(func():return a.state=="connected" and b.room.members.any(func(m):return m.id==a.peer_id and m.get("connected",false) and m.get("settling",false))),"guest resumes settlement")
 await create_timer(0.2).timeout
 check(is_instance_valid(result_ui) and screen.hud.get_node("BattleResult")==result_ui,"replay preserves existing result UI")
 screen._return_to_room()
 check(await until(func():return not is_instance_valid(menu.battle_screen) and not b.room.members.any(func(m):return m.get("settling",false))),"reconnected guest can return normally")
 b.disconnect_server();a.disconnect_server();b.queue_free();s.queue_free();menu.queue_free()
 await process_frame
 print("RESULTS failures=",failures)
 quit(1 if failures else 0)
