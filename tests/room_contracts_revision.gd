extends SceneTree
var checks:=0
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func until(predicate:Callable)->bool:
 var end:=Time.get_ticks_msec()+5000
 while not predicate.call() and Time.get_ticks_msec()<end:await process_frame
 return predicate.call()
func run():
 create_timer(35).timeout.connect(func():quit(2))
 var s=load("res://server/lobby_server.gd").new();s.port=0;root.add_child(s);s.listen()
 var endpoint="127.0.0.1:"+str(s.listener.get_local_port())
 var a=root.get_node("LobbyClient");var b=load("res://scripts/network/lobby_client.gd").new();var c=load("res://scripts/network/lobby_client.gd").new();root.add_child(b);root.add_child(c)
 a.connect_server(endpoint,"Host");b.connect_server(endpoint,"Unknown ping");c.connect_server(endpoint,"Lowest measured ping")
 await until(func():return a.state=="connected" and b.state=="connected" and c.state=="connected")
 a.create_room("Room contracts",36);await until(func():return not a.room.is_empty())
 var rid:int=int(a.room.id)
 check(str(a.room.settings.get("ai_difficulty", "")) == "hard", "room defaults to current hard AI setting")
 a.send({"type":"configure","settings":{"ai_difficulty":"normal"}})
 check(await until(func():return str(a.room.settings.get("ai_difficulty", "")) == "normal"), "AI difficulty setting synchronizes to room")
 a.send({"type":"configure","settings":{"faction":false}});await until(func():return not a.room.settings.faction)
 a.send({"type":"configure","settings":{"unit_cost_limit":1250,"formation_cost_limit":5000}})
 check(await until(func():return int(a.room.settings.unit_cost_limit)==1250 and int(a.room.settings.formation_cost_limit)==5000),"server accepts original COST cap options")
 b.join_room(rid);c.join_room(rid);await until(func():return a.room.members.size()==3)
 var extras: Array = []
 for index in range(3):
  var peer=load("res://scripts/network/lobby_client.gd").new();root.add_child(peer);extras.append(peer)
  peer.connect_server(endpoint,"Contract guest %d" % index)
  await until(func():return peer.state=="connected")
  peer.join_room(rid)
 await until(func():return a.room.members.size()==6)
 a.last_error=""
 a.send({"type":"configure","settings":{"submode":"expedition"}})
 check(await until(func():return not a.last_error.is_empty()),"six players cannot switch to contract mode")
 check(a.room.settings.submode=="order" and a.room.members.size()==6,"rejected switch preserves room and players")
 extras[2].leave_room();await until(func():return a.room.members.size()==5)
 a.send({"type":"configure","settings":{"submode":"expedition"}})
 check(await until(func():return a.room.settings.submode=="expedition" and int(a.room.capacity)==5),"contract room capacity is five")
 check(a.room.members.all(func(m):return int(m.team)==0),"contract players share one team")
 extras[2].last_error="";extras[2].join_room(rid)
 check(await until(func():return not extras[2].last_error.is_empty()),"sixth contract player rejected by server")
 check(a.room.members.size()==5,"contract roster remains five")
 a.send({"type":"configure","settings":{"submode":"order"}})
 check(await until(func():return a.room.settings.submode=="order" and int(a.room.capacity)>5),"faction mode restores map capacity")
 for peer in extras:
  if not peer.room.is_empty(): peer.leave_room()
 check(await until(func():return a.room.members.size()==3),"extra clients leave their seats before disconnect")
 for peer in extras:peer.disconnect_server();peer.queue_free()

 var original:Array=root.get_node("Session").formation.duplicate(true)
 var empty:Array=original.duplicate(true)
 for slot in empty:slot.enabled=false
 b.send({"type":"loadout","formation":empty})
 await until(func():return a.room.members.filter(func(m):return int(m.id)==b.peer_id)[0].formation==empty)
 b.send({"type":"ready","ready":true})
 check(await until(func():return not b.last_error.is_empty()),"empty formation receives validation feedback")
 check(not s.rooms[rid].members.filter(func(m):return int(m.id)==b.peer_id)[0].ready,"empty formation cannot become ready")
 b.send({"type":"loadout","formation":original});await until(func():return a.room.members.filter(func(m):return int(m.id)==b.peer_id)[0].formation==original)
 b.set_ready(true);await until(func():return a.room.members.filter(func(m):return int(m.id)==b.peer_id)[0].ready)
 var changed:Array=original.duplicate(true);changed[0].shield=not changed[0].shield
 b.send({"type":"loadout","formation":changed})
 check(await until(func():return a.room.members.filter(func(m):return int(m.id)==b.peer_id)[0].formation[0].shield==changed[0].shield),"changed loadout reaches other room clients")
 check(not a.room.members.filter(func(m):return int(m.id)==b.peer_id)[0].ready,"only changed player becomes unready")
 a.send({"type":"kick","id":b.peer_id})
 check(await until(func():return b.room.is_empty() and a.room.members.size()==2),"host kick removes human seat and closes its room UI")
 b.join_room(rid);await until(func():return a.room.members.size()==3)
 for member in s.rooms[rid].members:member.ping=22 if int(member.id)==c.peer_id else -1
 a.leave_room()
 check(await until(func():return int(c.room.host)==c.peer_id and int(b.room.host)==c.peer_id),"host migration prefers lowest measured ping over unknown")
 b.disconnect_server();c.disconnect_server();a.disconnect_server();s.queue_free();b.queue_free();c.queue_free();await process_frame
 print("ROOM CONTRACTS ",checks," checks, ",failures," failures");quit(1 if failures else 0)
