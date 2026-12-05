extends SceneTree
func _initialize():call_deferred("run")
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=50;session.room.enemies=50
 await process_frame;await process_frame
 var baseline=Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
 var results=[];var failed=false
 for cycle in range(3):
  seed(1818)
  var w=load("res://scripts/battle_world.gd").new();root.add_child(w)
  for actor in w.actors:actor.position=actor.initial_position;actor.set_deployment_pending(false)
  for frame in range(90):await physics_frame
  w.queue_free();root.get_node("GameAudio").stop_battle();root.get_node("MapCache").world=null
  await process_frame;await process_frame;await process_frame
  var entry={"cycle":cycle,"nodes":Performance.get_monitor(Performance.OBJECT_NODE_COUNT),"resources":Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),"objects":Performance.get_monitor(Performance.OBJECT_COUNT),"memory_bytes":OS.get_static_memory_usage(),"model_cache":root.get_node("Catalog").model_cache.size(),"pose_cache":load("res://scripts/gm_visual.gd").pose_cache.size(),"atlas_pages":load("res://scripts/rendering/unit_texture_atlas.gd").pages.size()}
  results.append(entry);print(JSON.stringify(entry))
  if entry.nodes>baseline+2:failed=true
 if results[-1].resources>results[0].resources+12:failed=true
 print("WORLD LIFETIME PASS=",not failed," baseline_nodes=",baseline)
 FileAccess.open("res://Tester/world-lifetime.json",FileAccess.WRITE).store_string(JSON.stringify(results,"\t"))
 quit(1 if failed else 0)
