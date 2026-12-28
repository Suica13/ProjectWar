extends SceneTree
func _initialize():call_deferred("run")
func run():
 var server=load("res://server/lobby_server.gd").new()
 server.dedicated=true
 for value in OS.get_cmdline_user_args():
  if value.begins_with("--port="):server.port=int(value.get_slice("=",1))
  elif value.begins_with("--bind="):server.bind_address=value.get_slice("=",1)
  elif value.begins_with("--name="):server.server_name=value.trim_prefix("--name=")
 root.add_child(server)
 var error=server.listen()
 if error!=OK:push_error("Lobby listen failed: "+error_string(error));quit(1);return
 print("PROJECTWAR LOBBY READY ",server.bind_address,":",server.port)
