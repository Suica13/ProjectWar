extends SceneTree
var failures:=0
var checks:=0
var received:Array=[]
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func until(predicate:Callable) -> bool:
 var end=Time.get_ticks_msec()+5000
 while not predicate.call() and Time.get_ticks_msec()<end:await process_frame
 return predicate.call()
func run():
 create_timer(25).timeout.connect(func():quit(1))
 var s=load("res://server/lobby_server.gd").new();s.port=0;root.add_child(s);s.listen()
 var endpoint="127.0.0.1:"+str(s.listener.get_local_port())
 var a=root.get_node("LobbyClient");var b=load("res://scripts/network/lobby_client.gd").new();root.add_child(b)
 a.connect_server(endpoint,"A");b.connect_server(endpoint,"B")
 await until(func():return a.state=="connected" and b.state=="connected")
 a.create_room("Authority",12)
 await until(func():return not a.room.is_empty())
 a.send({"type":"configure","settings":{"faction":false}});await until(func():return not a.room.settings.faction)
 check(a.room.authority_mode=="host","host authority is default")
 b.join_room(int(a.room.id));await until(func():return not b.room.is_empty())
 b.send({"type":"ai","action":"fill","team":0})
 check(await until(func():return b.last_error=="只有房主可以管理 AI"),"guest cannot spawn AI")
 a.send({"type":"ai","action":"add","team":0})
 check(await until(func():return a.room.members.size()==3),"host adds authoritative bot seat")
 a.send({"type":"ai","action":"clear"})
 check(await until(func():return a.room.members.size()==2),"clear AI preserves real players")
 b.set_ready(true);await until(func():return a.room.members[1].ready)
 a.start_battle()
 check(await until(func():return not a.battle.is_empty() and not b.battle.is_empty()),"start broadcasts a shared match identity")
 check(int(a.battle.authority)==a.peer_id and s.battles.workers.is_empty(),"host mode creates no server simulation worker")
 check(await until(func():return a.udp!=null and a.udp.ready() and b.udp!=null and b.udp.ready()),"UDP battle endpoints authenticated")
 a.battle_packet.connect(func(packet):received.append(packet))
 b.send({"type":"battle_input","battle_id":b.battle.id,"peer":a.peer_id,"data":load("res://scripts/network/battle_codec.gd").pack({"seq":1,"command":{"move":Vector2.RIGHT}})})
 check(await until(func():return not received.is_empty()),"player input routed to authority")
 check(int(received[-1].peer)==b.peer_id,"server overwrites spoofed sender identity")
 received.clear()
 b.battle_send("battle_snapshot",{"seq":99,"actors":[]})
 await create_timer(0.15).timeout
 check(received.is_empty(),"non-authority snapshot injection rejected")
 b.send({"type":"configure","settings":{"duration":300}})
 check(await until(func():return b.last_error=="对战期间不能修改房间"),"room settings locked during match")
 a.disconnect_server()
 check(await until(func():return not b.battle.is_empty() and int(b.room.host)==b.peer_id and int(b.battle.authority)==b.peer_id),"host departure preserves match and transfers authority")
 b.disconnect_server();b.queue_free();s.queue_free();await process_frame
 print("NETWORK AUTHORITY ",checks," checks, ",failures," failures")
 quit(1 if failures else 0)
