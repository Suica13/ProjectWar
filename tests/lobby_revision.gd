extends SceneTree
var checks:=0
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func until(predicate:Callable,timeout:int=5000) -> bool:
 var deadline:=Time.get_ticks_msec()+timeout
 while not predicate.call() and Time.get_ticks_msec()<deadline:await process_frame
 return predicate.call()
func run():
 root.size=Vector2i(1280,720)
 create_timer(35).timeout.connect(func():print("FAIL: lobby test timeout");quit(1))
 var server=load("res://server/lobby_server.gd").new();server.port=0;root.add_child(server)
 if server.listen()!=OK:check(false,"listen");quit(1);return
 var endpoint="127.0.0.1:"+str(server.listener.get_local_port())
 var a=root.get_node("LobbyClient");var b=load("res://scripts/network/lobby_client.gd").new();root.add_child(b)
 check(a.parse_address("[::1]:7777").port==7777,"IPv6 endpoint parsing")
 for invalid in ["host","host:0","host:65536","http://host:7777","host:x"]:check(a.parse_address(invalid).is_empty(),"reject invalid address "+invalid)
 a.servers[0].address=endpoint;a.refresh_servers()
 check(await until(func():return a.servers[0].state=="在线"),"real status probe reports online")
 check(a.servers[0].players==0 and a.servers[0].latency>=0,"probe reports real population and round trip")
 a.connect_server(endpoint,"测试房主");b.connect_server(endpoint,"测试客户端")
 if not await until(func():return a.state=="connected" and b.state=="connected"):check(false,"two clients connect");quit(1);return
 check(await until(func():return a.players==2 and b.players==2),"two authenticated clients counted")
 a.create_room("联机测试房间",2)
 if not await until(func():return not a.room.is_empty()):check(false,"create room");quit(1);return
 var rid:=int(a.room.id)
 # This test shares one default loadout across both teams. Validate readiness without faction filtering.
 a.send({"type":"configure","settings":{"faction":false}});await until(func():return not a.room.settings.faction)
 check(await until(func():return b.rooms.size()==1),"room discovery broadcasts to second client")
 b.join_room(rid)
 check(await until(func():return not b.room.is_empty() and a.room.members.size()==2),"join synchronizes both clients")
 var image:=Image.create(96,96,false,Image.FORMAT_RGB8);image.fill(Color.CORAL)
 var portrait:String="jpeg:"+Marshalls.raw_to_base64(image.save_jpg_to_buffer(0.65))
 a.send({"type":"portrait_set","value":portrait})
 var portrait_key:String=portrait.sha256_text()
 check(await until(func():return b.room.members.any(func(m):return int(m.id)==a.peer_id and m.get("portrait","")==portrait_key)),"uploaded portrait key synchronizes in existing room")
 b.room_portrait(portrait_key)
 check(await until(func():return b.portraits.get(portrait_key,"")==portrait),"uploaded portrait pixels fetched independently")
 check(b.room_portrait(portrait_key).get_width()==96,"uploaded room portrait decodes at intended size")
 var old_peer:int=b.peer_id
 b.wire.close()
 check(await until(func():return b.state=="reconnecting"),"socket loss enters automatic reconnect")
 check(await until(func():return b.state=="connected" and not b.room.is_empty()),"automatic reconnect restores room")
 check(b.peer_id==old_peer and a.room.members.size()==2,"reconnect preserves identity and creates no duplicate seat")
 b.set_ready(true)
 check(await until(func():return a.room.members[1].ready),"ready state authoritative synchronization")
 # Reject guessed credentials without stealing or duplicating a live identity.
 var impostor=load("res://scripts/network/lobby_client.gd").new();root.add_child(impostor)
 impostor.connect_server(endpoint,"Impostor");impostor.resume_token="0".repeat(64)
 check(await until(func():return impostor.state=="connected" and impostor.peer_id!=a.peer_id and impostor.peer_id!=b.peer_id),"expired resume falls back to a fresh identity without taking over players")
 check(a.state=="connected" and b.state=="connected","invalid token cannot take over existing players")
 impostor.disconnect_server();impostor.queue_free()
 a.send({"type":"ai","action":"fill","team":0});await until(func():return a.room.members.filter(func(m):return int(m.team)==0).size()==18)
 check(a.room.members.filter(func(m):return int(m.id)==b.peer_id)[0].ready,"AI fill preserves player ready state")
 b.set_team(0)
 check(await until(func():return b.last_error=="该队伍已满"),"team capacity enforced by server")
 var observer=load("res://scripts/network/lobby_client.gd").new();root.add_child(observer);observer.connect_server(endpoint,"Observer")
 await until(func():return observer.state=="connected")
 observer.join_room(rid);await until(func():return not observer.room.is_empty())
 check(a.room.members.filter(func(m):return int(m.id)==b.peer_id)[0].ready,"joining player preserves other ready flags")
 observer.leave_room();await until(func():return observer.room.is_empty())
 check(a.room.members.filter(func(m):return int(m.id)==b.peer_id)[0].ready,"departing player preserves other ready flags")
 observer.disconnect_server();observer.queue_free()
 var map_test_members:Array=server.rooms[rid].members.duplicate(true)
 a.send({"type":"configure","settings":{"map":"DENSE_FOREST"}})
 check(await until(func():return a.room.settings.map=="DENSE_FOREST" and a.room.capacity==18),"map switch applies actual smaller capacity")
 check(a.room.members.filter(func(m):return int(m.team)==0).size()==9 and a.room.members.any(func(m):return int(m.id)==b.peer_id),"smaller map removes AI first and preserves human seats")
 # Build an oversized human roster to verify rejection is atomic and informative.
 var original_members:Array=server.rooms[rid].members.duplicate(true)
 server.rooms[rid].settings.map="NEWCITY_01";server.rooms[rid].capacity=36
 for i in range(19):server.rooms[rid].members.append({"id":1000+i,"name":"Reserved human","team":i%2,"ready":false})
 a.send({"type":"configure","settings":{"map":"DENSE_FOREST"}})
 check(await until(func():return a.last_error=="目标地图只支持18人"),"human overflow reports exact target map capacity")
 check(server.rooms[rid].settings.map=="NEWCITY_01" and server.rooms[rid].capacity==36,"rejected map change keeps previous map and capacity")
 server.rooms[rid].members=map_test_members;server.rooms[rid].settings.map="NEWCITY_01";server.rooms[rid].capacity=36;server.publish_room(rid)

 b.chat("中文聊天 / こんにちは")
 check(await until(func():return str(a.room.messages[-1].text)=="中文聊天 / こんにちは"),"unicode chat delivered")
 b.send({"type":"start"})
 check(await until(func():return b.last_error=="只有房主可以开始作战"),"nonhost start rejected")
 var c=load("res://scripts/network/lobby_client.gd").new();root.add_child(c);c.connect_server(endpoint,"第三位")
 check(await until(func():return c.state=="connected"),"third independent connection")
 a.send({"type":"ai","action":"fill","team":1});await until(func():return a.room.members.size()==36)
 c.join_room(rid)
 check(await until(func():return c.last_error.contains("已满")),"full room rejects join")
 c.send({"type":"create","name":"非法","capacity":"oops"})
 check(await until(func():return c.last_error=="无效房间人数"),"malformed capacity rejected without server failure")
 b.send({"type":"configure","settings":{"duration":180}})
 check(await until(func():return b.last_error=="只有房主可以修改设置"),"guest cannot change room settings")
 a.send({"type":"configure","settings":{"duration":300}})
 check(await until(func():return b.room.get("settings",{}).get("duration")==300 and not b.room.members[1].ready),"host settings synchronize and reset ready")
 a.leave_room()
 check(await until(func():return a.room.is_empty() and int(b.room.host)==b.peer_id),"host departure migrates authority")
 b.disconnect_server()
 check(b.state=="disconnected" and b.wire==null,"local disconnect is immediate")
 check(await until(func():return server.rooms.is_empty() and a.rooms.is_empty()),"last disconnect deletes room and refreshes list")
 check(await until(func():return b.departing_wire==null),"goodbye connection released")
 # Exercise actual authored pages using a real server connection.
 var menu=load("res://scenes/main_menu/menu.tscn").instantiate();root.add_child(menu)
 menu.show_page("create_battle");await process_frame
 check(menu.page_content.get_child(0).has_node("Choices/Multiplayer"),"create battle is authored scene")
 menu.page_content.get_child(0).get_node("Choices/Multiplayer").pressed.emit()
 await process_frame;await process_frame
 # A is already connected, so server browser routes to the actual room list.
 check(await until(func():return menu.current_page=="room_browser"),"connected client opens room list")
 var browser=menu.page_content.get_child(0)
 check(browser.get_node("Actions/Create").text=="创建房间" and not browser.has_node("Actions/Training"),"bottom-right action is create room")
 check(browser.get_node("Table/Column/Scroll/Rows").get_child_count()>0,"empty room list shows placeholder")
 browser.get_node("Actions/Create").pressed.emit();await process_frame
 var dialog=browser.get_children().filter(func(node):return node is Window)[0]
 await process_frame;await process_frame
 var confirm=dialog.find_child("Confirm",true,false);var cancel=dialog.find_child("Cancel",true,false)
 check(confirm.text=="确认创建" and cancel.text=="取消" and confirm.is_visible_in_tree(),"explicit create and cancel actions visible")
 var button_rect=confirm.get_global_rect()
 check(button_rect.position.y>=0 and button_rect.end.y<=dialog.size.y,"create button fits inside dialog")
 check(dialog.find_child("Map",true,false).get_global_rect().end.y<button_rect.position.y,"form does not overlap confirmation buttons")
 check(dialog.position.y+button_rect.end.y<=root.size.y,"confirmation fits inside application viewport")
 check(not dialog.has_node("Form/Authority"),"no authority selector")
 dialog.get_node("Form/RoomName").text="   ";dialog.get_node("Form/RoomName").text_changed.emit("   ")
 check(confirm.disabled,"blank room name disables confirmation")
 dialog.get_node("Form/RoomName").text="UI创建的房间";dialog.get_node("Form/RoomName").text_changed.emit("UI创建的房间")
 if DisplayServer.get_name()!="headless":
  await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/verification/create-room-dialog.png")
 confirm.pressed.emit()
 check(await until(func():return menu.current_page=="multiplayer_room"),"create dialog enters actual multiplayer room")
 check(menu.page_content.get_child(0).scene_file_path=="res://scenes/main_menu/pages/lobby/room.tscn" and menu.page_content.get_child(0).online_mode,"online room reuses offline scene")
 check(menu.page_content.get_child(0).has_node("Body/Left/Teams/TeamA/Column/Seats/Seat0"),"shared room has paginated team cards")
 check(menu.page_content.get_child(0).get_node("Body/SettingsPanel/SettingsScroll/Settings/DurationRow/Duration").selected==2,"wire numeric settings select correct UI option")
 check(root.get_node("Session").room.get("online",false) and not is_instance_valid(menu.battle_screen),"online lobby projects room without launching local battle")
 a.reconnect_timeout_ms=600
 server.queue_free();await process_frame
 check(await until(func():return a.state=="disconnected" and menu.current_page=="server_browser"),"server loss returns to connection page")
 check(a.room.is_empty() and a.rooms.is_empty(),"disconnect clears stale room data")
 var replacement=load("res://server/lobby_server.gd").new();replacement.port=int(endpoint.get_slice(":",1));root.add_child(replacement)
 check(replacement.listen()==OK,"restart lobby on same endpoint")
 a.connect_server(endpoint,"Reconnect after restart")
 check(await until(func():return a.state=="connected"),"connection page reconnects after expired server session")
 a.disconnect_server();replacement.queue_free();await process_frame
 check(not a.valid_packet({"type":"welcome","protocol":1,"peer_id":{},"name":"bad"}),"malformed server identity rejected")
 check(not a.valid_packet({"type":"rooms","players":1,"rooms":[null]}),"malformed room rows rejected")
 a.disconnect_server();b.queue_free();c.disconnect_server();c.queue_free();menu.queue_free();await process_frame
 print("LOBBY REVISION ",checks," checks, ",failures," failures")
 quit(1 if failures else 0)
