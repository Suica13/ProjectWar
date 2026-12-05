extends SceneTree
func _initialize():call_deferred("run")
func settle():
 for i in range(8):await process_frame
 await RenderingServer.frame_post_draw
func run():
 root.size=Vector2i(1280,720)
 var menu=load("res://scenes/main_menu/menu.tscn").instantiate();root.add_child(menu)
 for page in ["create_battle","server_browser"]:
  menu.show_page(page);await settle();root.get_texture().get_image().save_png("res://artifacts/verification/"+page+".png")
 var server=load("res://server/lobby_server.gd").new();server.port=0;root.add_child(server);server.listen()
 var client=root.get_node("LobbyClient");client.connect_server("127.0.0.1:"+str(server.listener.get_local_port()),"测试驾驶员")
 var deadline=Time.get_ticks_msec()+5000
 while client.state!="connected" and Time.get_ticks_msec()<deadline:await process_frame
 menu.show_page("room_browser");await settle();root.get_texture().get_image().save_png("res://artifacts/verification/room_browser.png")
 client.create_room("测试服务器的对战房间",100)
 while client.room.is_empty() and Time.get_ticks_msec()<deadline:await process_frame
 await settle();root.get_texture().get_image().save_png("res://artifacts/verification/multiplayer_room.png")
 client.disconnect_server();server.queue_free();menu.queue_free();await process_frame;quit()
