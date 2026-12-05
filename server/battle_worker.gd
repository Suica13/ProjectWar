extends Node
var world
var started:=false
func _ready():
 var path=""
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with("--battle-worker="):path=arg.trim_prefix("--battle-worker=")
 if path.is_empty() or not FileAccess.file_exists(path):push_error("Worker ticket file missing");get_tree().quit(1);return
 var ticket=JSON.parse_string(FileAccess.get_file_as_string(path))
 DirAccess.remove_absolute(path)
 if not ticket is Dictionary:push_error("Invalid worker ticket");get_tree().quit(1);return
 print("WORKER connecting to lobby port ",ticket.port)
 LobbyClient.problem.connect(func(message):print("WORKER ERROR ",message))
 GameAudio.enabled=false;Session.settings.particles=false;Session.settings.shadows=false
 LobbyClient.worker_ticket=str(ticket.token)
 LobbyClient.battle_started.connect(func():
  print("WORKER starting simulation")
  preload("res://scripts/network/online_battle.gd").configure_session()
  world=load("res://scripts/battle_world.gd").new();add_child(world);started=true
  for actor in world.actors:actor.visual.set_process(false);actor.set_process(false)
  for presentation in [world.propulsion_fx,world.blade_trails,world.environment_fx,world.combat_fx,world.system_ground_fx,world.projectile_system]:presentation.set_process(false))
 LobbyClient.changed.connect(func():
  if LobbyClient.state=="disconnected":print("WORKER lost connection");get_tree().quit(1))
 LobbyClient.battle_closed.connect(func(_reason):get_tree().quit())
 LobbyClient.connect_server("127.0.0.1:"+str(int(ticket.port)),"Simulation")
 get_tree().create_timer(55).timeout.connect(func():
  if not started:get_tree().quit(1))
