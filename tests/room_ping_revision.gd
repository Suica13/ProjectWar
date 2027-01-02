extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func until(predicate:Callable) -> bool:
 var deadline=Time.get_ticks_msec()+6000
 while not predicate.call() and Time.get_ticks_msec()<deadline:await process_frame
 return predicate.call()
func run():
 root.size=Vector2i(1280,720)
 var server=load("res://server/lobby_server.gd").new();server.port=0;root.add_child(server);server.listen()
 var endpoint="127.0.0.1:"+str(server.listener.get_local_port())
 var a=root.get_node("LobbyClient");var b=load("res://scripts/network/lobby_client.gd").new();root.add_child(b)
 a.connect_server(endpoint,"Ping host");b.connect_server(endpoint,"Ping guest")
 check(await until(func():return a.state=="connected" and b.state=="connected"),"two peers connected")
 a.create_room("Ping room",36);await until(func():return not a.room.is_empty())
 b.join_room(int(a.room.id));await until(func():return not b.room.is_empty())
 # This test shares one default loadout across both teams. Validate readiness without faction filtering.
 a.send({"type":"configure","settings":{"faction":false}});await until(func():return not a.room.settings.faction)
 b.set_ready(true);await until(func():return a.room.members.size()==2 and a.room.members[1].ready)
 a.ping();b.ping()
 check(await until(func():return a.room.members.all(func(m):return int(m.get("ping",-1))>=0)),"server measures both peers RTT and publishes it")
 check(a.room.members[1].ready,"ping refresh preserves ready state")
 var page=load("res://scenes/main_menu/pages/lobby/room.tscn").instantiate();page.online_mode=true;root.add_child(page)
 await process_frame;await process_frame
 var column=page.team_column(0)
 var row=column.get_node("Seats/Seat0/Margin/Row/Info/StatusRow")
 check(row.get_node("Ping").text.ends_with(" ms"),"room card displays measured milliseconds")
 check(row.get_node("Ping").position.x>row.get_node("Status").position.x,"ping is right of readiness label")
 var guest_team=int(a.room.members[1].team)
 var guest_index=a.room.members.filter(func(m):return int(m.team)==guest_team).find_custom(func(m):return m.id==b.peer_id)
 var guest_label=page.team_column(guest_team).get_node("Seats/Seat%d/Margin/Row/Info/StatusRow/Status"%guest_index)
 check(guest_label.modulate==Color("9aeecc"),"ready guest stays green")
 b.set_ready(false)
 check(await until(func():return guest_label.text=="未准备" and guest_label.modulate==Color("ffd447")),"only unready guest status turns yellow")
 check(row.get_node("Status").modulate==Color("9aeecc"),"host color is unchanged")
 b.set_ready(true)
 check(await until(func():return guest_label.text=="✓ 已准备" and guest_label.modulate==Color("9aeecc")),"readiness change clears yellow text")
 var newcomer=load("res://scripts/network/lobby_client.gd").new();root.add_child(newcomer)
 newcomer.connect_server(endpoint,"Relief")
 for team in 2:page.team_column(team).get_node("Head/Fill").pressed.emit()
 var full=await until(func():return newcomer.state=="connected" and a.room.members.size()==int(a.room.capacity))
 check(full,"both teams fill before a player takes over an AI")
 if full:
  var last=a.room.members.size()-1
  newcomer.join_room(int(a.room.id),0,1)
  var joined=await until(func():return int(a.room.members[last].id)==newcomer.peer_id and not newcomer.room.is_empty())
  check(joined,"B replacement retains the final network seat")
  if joined:
   var blue=page.team_column(0)
   var red=page.team_column(1)
   var name_path="Seats/Seat1/Margin/Row/Info/Name"
   check(red.get_node(name_path).text=="Relief" and guest_label.text=="✓ 已准备","B shows both humans first and keeps the original guest first")
   newcomer.set_team(0)
   check(await until(func():return blue.get_node(name_path).text=="Relief"),"A displays a late team swap directly under the host")
   check(int(a.room.members[last].id)==newcomer.peer_id and red.get_node(name_path).text.begins_with("AI-"),"network order preserved and B row refreshed")
   blue.get_node("Pagination/Next").pressed.emit()
   var bot_name=blue.get_node("Seats/Seat0/Margin/Row/Info/Name").text
   blue.get_node("Seats/Seat0/Margin/Row/Remove").pressed.emit()
   check(await until(func():return not a.room.members.any(func(m):return m.name==bot_name)),"page two removes exactly the displayed AI")
   blue.get_node("Pagination/Previous").pressed.emit()
   blue.get_node("Seats/Seat1/Margin/Row/Remove").pressed.emit()
   check(await until(func():return newcomer.room.is_empty() and a.room.members.size()==int(a.room.capacity)-2),"kick targets the displayed human instead of a bot")
 newcomer.disconnect_server();newcomer.queue_free()
 a.disconnect_server();b.disconnect_server();page.queue_free();b.queue_free();server.queue_free();await process_frame
 print("ROOM PING failures=",failures);quit(failures)
