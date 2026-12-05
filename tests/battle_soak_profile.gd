extends SceneTree
func _initialize():call_deferred("run")
func stats(values:Array)->Dictionary:
 values.sort();var sum:=0.0
 for v in values:sum+=v
 return {"mean":sum/maxi(1,values.size()),"p95":values[int((values.size()-1)*0.95)] if not values.is_empty() else 0,"samples":values.size()}
func run():
 create_timer(1250).timeout.connect(func():quit(2))
 root.size=Vector2i(1920,1080);DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED);Engine.max_fps=0
 var s=root.get_node("Session");var results:Array=[]
 for round in range(6):
  var map_id=["NEWCITY_01","DENSE_FOREST","DOANS_ISLAND"][round%3]
  var count=50 if round%2==0 else 18
  seed(1818);s.reset_formation();s.create_room();s.room.map=map_id;s.room.team_size=count;s.room.enemies=count;s.room.duration=600;s.settings.particles=true;s.settings.shadows=true;s.settings.limitWorldPixels=false
  var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();screen.set_script(load("res://tests/profile_battle_screen.gd"));root.add_child(screen)
  var w=screen.world;w.projectile_system.rng.seed=1818
  screen.selection_remaining=0;screen._deploy()
  var start:=Time.get_ticks_usec();var previous:=start;var times:Array=[];var physics:Array=[];var visible:=0;var shots:=0;var camera_clock:=0.0;var frames:=0;var camera_index:=0
  while Time.get_ticks_usec()-start<150000000 and not w.ended:
   await process_frame
   await RenderingServer.frame_post_draw
   var now:=Time.get_ticks_usec();var delta:float=(now-previous)/1000000.0;previous=now;frames+=1
   if now-start>10000000:times.append(delta*1000);physics.append(w.physics_usec/1000.0)
   visible=maxi(visible,w.actors.filter(func(a):return a.presentation_active).size());shots=maxi(shots,w.projectiles.size())
   # Follow a different live ally periodically to exercise view entry/exit and map caches.
   camera_clock+=delta
   if camera_clock>20:
    camera_clock=0;camera_index+=1
    var allies=w.actors.filter(func(a):return a.team==w.player.team and a.hp>0 and not a.awaiting_deployment)
    if not allies.is_empty():w.camera_target=allies[camera_index%allies.size()]
   if screen.deploying and screen.selection_remaining<=0:
    for slot in range(4):
     if s.formation[slot].enabled and float(screen.ready_at[slot])<=w.elapsed:screen.selected_formation=slot;screen._deploy();break
  var entry={"round":round,"window":root.size,"world_viewport":w.get_viewport_rect().size,"map":map_id,"actors":count*2,"seconds":(Time.get_ticks_usec()-start)/1000000.0,"simulated":w.elapsed,"frame_ms":stats(times),"physics_ms":stats(physics),"snapshot_ms":stats(screen.snapshot_times),"visible_peak":visible,"shots_peak":shots,"ended":w.ended,"memory_live":OS.get_static_memory_usage(),"nodes_live":Performance.get_monitor(Performance.OBJECT_NODE_COUNT)}
  screen.queue_free();root.get_node("GameAudio").stop_battle();root.get_node("MapCache").world=null
  await process_frame;await process_frame;await process_frame
  entry["memory_after_free"]=OS.get_static_memory_usage();entry["nodes_after_free"]=Performance.get_monitor(Performance.OBJECT_NODE_COUNT);entry["resources_after_free"]=Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)
  results.append(entry);print("SOAK ",JSON.stringify(entry));FileAccess.open("res://Tester/battle-soak-final.json",FileAccess.WRITE).store_string(JSON.stringify(results,"  "))
 print("BATTLE SOAK COMPLETE");quit()
