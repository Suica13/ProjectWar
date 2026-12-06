extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(value:bool,title:String):
 print("PASS: " if value else "FAIL: ",title)
 if not value:failures+=1
func until(predicate:Callable) -> bool:
 var deadline:=Time.get_ticks_msec()+5000
 while not predicate.call() and Time.get_ticks_msec()<deadline:await process_frame
 return predicate.call()
func run():
 create_timer(25).timeout.connect(func():quit(1))
 var console=load("res://server/server_console.gd").new()
 console.config_path="user://server-console-test.cfg";root.add_child(console)
 check(not is_instance_valid(console.server) and console.stop_button.disabled,"GUI waits for start")
 var reservation:=TCPServer.new();reservation.listen(0,"127.0.0.1")
 var port:=reservation.get_local_port();console.port_input.value=port;console.bind_input.text="127.0.0.1"
 await process_frame
 console.port_input.get_line_edit().text=str(port)
 console.start_button.pressed.emit();await process_frame
 check(not is_instance_valid(console.server) and console.status.text.contains("启动失败"),"occupied port leaves GUI available with error")
 reservation.stop()
 var udp_reservation:=PacketPeerUDP.new();udp_reservation.bind(port,"127.0.0.1")
 Engine.print_error_messages=false
 console.start_button.pressed.emit();await process_frame
 Engine.print_error_messages=true
 check(not is_instance_valid(console.server),"occupied UDP port prevents partial TCP-only startup")
 var tcp_check:=TCPServer.new()
 check(tcp_check.listen(port,"127.0.0.1")==OK,"UDP startup failure releases TCP listener")
 tcp_check.stop();udp_reservation.close();console.start_button.pressed.emit()
 check(is_instance_valid(console.server) and console.server.listener.is_listening(),"start button opens selected port")
 check(console.start_button.disabled and not console.stop_button.disabled and not console.port_input.editable,"running controls prevent duplicate start")
 var a=root.get_node("LobbyClient");var b=load("res://scripts/network/lobby_client.gd").new();root.add_child(b)
 var endpoint:="127.0.0.1:"+str(port);a.connect_server(endpoint,"GUI host");b.connect_server(endpoint,"GUI guest")
 check(await until(func():return a.state=="connected" and b.state=="connected"),"two real clients connect")
 a.create_room("控制台测试房间",100)
 check(await until(func():return not a.room.is_empty()),"real room created")
 b.join_room(int(a.room.id));await until(func():return not b.room.is_empty())
 console.refresh_stats()
 check(console.stats.text.contains("在线玩家 2") and console.stats.text.contains("房间 1"),"console shows live player and room counts")
 check(console.room_list.get_root().get_child_count()==1,"room table contains actual room")
 if DisplayServer.get_name()!="headless":
  await process_frame;await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://Tester/server-console.png")
 console.stop_button.pressed.emit();await process_frame
 check(await until(func():return a.state=="disconnected" and b.state=="disconnected"),"stop disconnects all players")
 check(console.stats.text.contains("在线玩家 0") and console.stats.text.contains("房间 0"),"stop clears statistics")
 console.start_button.pressed.emit()
 check(is_instance_valid(console.server) and console.server.listener.is_listening(),"restart reuses released port")
 console.stop_server();console.queue_free();b.queue_free();await process_frame
 print("SERVER CONSOLE failures=",failures);quit(1 if failures else 0)
