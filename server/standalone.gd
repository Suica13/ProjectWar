extends Node
func _ready():
 for value in OS.get_cmdline_user_args():
  if value.begins_with("--battle-worker="):
   add_child(load("res://server/battle_worker.gd").new());return
 if DisplayServer.get_name()!="headless":
  add_child(load("res://server/server_console.gd").new());return
 var server=preload("res://server/lobby_server.gd").new()
 var config=ConfigFile.new()
 var config_path=OS.get_executable_path().get_base_dir().path_join("server.cfg")
 var error=config.load(config_path)
 if error!=OK and error!=ERR_FILE_NOT_FOUND:
  push_error("Cannot read server.cfg: "+error_string(error));get_tree().quit(1);return
 server.bind_address=str(config.get_value("server","bind","0.0.0.0"))
 server.port=int(config.get_value("server","port",13450))
 server.server_name=str(config.get_value("server","name","ProjectWar Server"))
 for value in OS.get_cmdline_user_args():
  if value.begins_with("--port="):server.port=int(value.trim_prefix("--port="))
  elif value.begins_with("--bind="):server.bind_address=value.trim_prefix("--bind=" )
  elif value.begins_with("--name="):server.server_name=value.trim_prefix("--name=")
 if server.port<1 or server.port>65535:
  push_error("Invalid port (expected 1-65535)");get_tree().quit(1);return
 server.turn_config_path=config_path
 add_child(server)
 error=server.listen()
 if error!=OK:push_error("Lobby listen failed: "+error_string(error));get_tree().quit(1);return
 print("PROJECTWAR LOBBY READY ",server.bind_address,":",server.port," | ",server.server_name)
