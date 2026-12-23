extends SceneTree
func _initialize():call_deferred("run")
func stats(values:Array)->Dictionary:
 values.sort();var sum:=0.0
 for v in values:sum+=v
 return {"mean":sum/maxi(1,values.size()),"p95":values[int((values.size()-1)*0.95)] if not values.is_empty() else 0,"samples":values.size()}
func run():
 var weather_cycle := "--weather-cycle" in OS.get_cmdline_user_args()
 var rounds:=8;var phase_seconds:=150.0;var label:="018-soak"
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with("--rounds="):rounds=clampi(int(arg.trim_prefix("--rounds=")),1,24)
  if arg.begins_with("--seconds="):phase_seconds=clampf(float(arg.trim_prefix("--seconds=")),30,900)
  if arg.begins_with("--label="):label=arg.trim_prefix("--label=")
 create_timer(rounds*(phase_seconds+90)).timeout.connect(func():quit(2))
 root.size=Vector2i(1920,1080);DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED);Engine.max_fps=0
 var s=root.get_node("Session");var results:Array=[]
 for round in range(rounds):
  var map_id=["NEWCITY_01","DENSE_FOREST","DOANS_ISLAND","ORBITAL_FRONT_3BASE"][round%4]
  if weather_cycle: map_id=["PVP_NY_1","PVP_RIVER_DAY","DOANS_ISLAND","DENSE_FOREST"][round%4]
  var count=50 if (round/4)%2==0 else 18
  seed(1818);s.reset_formation();s.create_room();s.select_map(map_id);s.room.team_size=count;s.room.enemies=count;s.room.duration=maxf(600,phase_seconds*2);s.settings.particles=true;s.settings.shadows=true;s.settings.limitWorldPixels=false
  var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();screen.set_script(load("res://tests/profile_battle_screen.gd"));root.add_child(screen)
  var w=screen.world;w.projectile_system.rng.seed=1818
  if s.city.id!=map_id:push_error("Soak map mismatch");quit(3);return
  if weather_cycle: screen.set_weather(["rain","fog","clear","snow"][round%4],1.0)
  screen.selection_remaining=0;screen._deploy()
  var start:=Time.get_ticks_usec();var previous:=start;var times:Array=[];var physics:Array=[];var visible:=0;var shots:=0;var camera_clock:=0.0;var frames:=0;var camera_index:=0;var progress_at:=0.0
  while Time.get_ticks_usec()-start<phase_seconds*1000000 and not w.ended:
   await process_frame
   await RenderingServer.frame_post_draw
   var now:=Time.get_ticks_usec();var delta:float=(now-previous)/1000000.0;previous=now;frames+=1
   if now-start>10000000:times.append(delta*1000);physics.append(w.physics_usec/1000.0)
   if now-start>progress_at*1000000:
    progress_at+=60;print("SOAK PROGRESS round=",round," map=",map_id," wall_seconds=",(now-start)/1000000.0," simulated=",w.elapsed)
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
  var entry={"weather":screen.weather,"renderer":RenderingServer.get_current_rendering_method(),"native_movement":w.actors.any(func(a):return a.motor.native_kernel!=null and a.motor.use_native),"round":round,"window":root.size,"world_viewport":w.get_viewport_rect().size,"map":map_id,"loaded_map":s.city.id,"actors":count*2,"seconds":(Time.get_ticks_usec()-start)/1000000.0,"simulated":w.elapsed,"frame_ms":stats(times),"physics_ms":stats(physics),"snapshot_ms":stats(screen.snapshot_times),"visible_peak":visible,"shots_peak":shots,"ended":w.ended,"memory_live":OS.get_static_memory_usage(),"nodes_live":Performance.get_monitor(Performance.OBJECT_NODE_COUNT)}
  screen.queue_free();root.get_node("GameAudio").stop_battle();root.get_node("MapCache").world=null
  await process_frame;await process_frame;await process_frame
  if shots==0 or frames<100 or entry.simulated<phase_seconds*0.5 and not entry.ended:
   push_error("Soak did not exercise combat");quit(4);return
  entry["memory_after_free"]=OS.get_static_memory_usage();entry["nodes_after_free"]=Performance.get_monitor(Performance.OBJECT_NODE_COUNT);entry["resources_after_free"]=Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)
  results.append(entry);print("SOAK ",JSON.stringify(entry));FileAccess.open("res://Tester/battle-soak-"+label+".json",FileAccess.WRITE).store_string(JSON.stringify(results,"  "))
 print("BATTLE SOAK COMPLETE");quit()
