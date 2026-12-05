extends SceneTree
func _initialize():call_deferred("run")
func run():
 var s=root.get_node("Session");s.reset_formation();s.create_room();s.room.team_size=1;s.room.enemies=0
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false)
 var a=w.player;var visual=a.visual;var maximum:=0;var failed:=false
 for i in range(60):
  a.configure(s.default_config(["RGM_79","RX_75R","Type61"][i%3]))
  maximum=maxi(maximum,visual.sprites.size())
  if visual.get_child_count()>maximum:failed=true
  for layer in visual.active_layers:
   if not is_instance_valid(visual.sprites[layer.name]) or visual.sprites[layer.name].texture==null:failed=true
  if a.visual.rotation!=a.facing:visual.rotation=a.facing
 print("SPRITE POOL nodes=",visual.get_child_count()," maximum_layers=",maximum," failed=",failed)
 w.queue_free();await process_frame;await process_frame;quit(1 if failed else 0)
