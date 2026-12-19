extends Node
func _ready(): call_deferred("run")
func run():
 var root=get_tree().root
 root.size=Vector2i(int(argument("width","1280")),int(argument("height","720")))
 DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
 Engine.max_fps=maxi(0,int(argument("fps","0")))
 seed(int(argument("seed","1818")))
 var session=root.get_node("Session")
 session.reset_formation()
 session.create_room()
 var selected=argument("map","")
 if not selected.is_empty(): session.select_map(selected)
 session.room.team_size=int(argument("team-size","50"))
 session.room.enemies=int(argument("enemies",str(session.room.team_size)))
 session.settings.particles=true
 session.settings.shadows=true
 session.settings.limitWorldPixels=false
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();screen.set_script(load("res://scripts/debug/battle_benchmark_screen.gd"));screen.theme=get_parent().theme;root.add_child(screen)
 screen.world.projectile_system.rng.seed=int(argument("seed","1818"))
 screen.selection_remaining=0;screen._deploy()
 for i in range(180):await get_tree().physics_frame
 var w=screen.world
 RenderingServer.viewport_set_measure_render_time(w.get_viewport().get_viewport_rid(),true)
 if "no-fx" in OS.get_cmdline_user_args():session.settings.particles=false
 var report=[]
 print("MODEL nodes=", Performance.get_monitor(Performance.OBJECT_NODE_COUNT), " sprite_layers=", w.actors.reduce(func(total,a):return total+a.visual.layers.size(),0), " native=", w.player.motor.native_kernel != null)
 for phase in [argument("view","spawn")]:
  if phase=="front": follow_front(w)
  if phase=="contact":
   var used={}
   for i in range(w.actors.size()):
    var a=w.actors[i]
    var center=w.city.open_cell(Vector2(session.city.width*0.5-600+a.team*650+(i%3)*90,session.city.height*0.5-400+(i%6)*110))
    var chosen=center
    var found=false
    for radius in range(30):
     for x in range(-radius,radius+1):
      for y in range(-radius,radius+1):
       var cell=center+Vector2i(x,y)
       if w.city.grid.is_in_boundsv(cell) and not w.city.grid.is_point_solid(cell) and not used.has(cell):chosen=cell;found=true;break
      if found:break
     if found:break
    used[chosen]=true
    a.position=w.city.grid.get_point_position(chosen);a.path=PackedVector2Array();a.path_refresh=0;a.reset_physics_interpolation()
  var times=[];var calls=[];var physics=[];var ui=[];var gpu=[];var render_cpu=[];var process_times=[];var start=Time.get_ticks_usec();var previous=start;var elapsed_start=w.elapsed;var profiles=w.profile_totals.duplicate();var ticks=Engine.get_physics_frames();var projectiles=0;var visible=0;var memory_samples=[];var next_memory=0
  # --fixed-fps 60 plus --benchmark-frames=N makes A/B runs simulate the same ticks.
  var frames:=int(argument("frames","0"))
  var budget_usec:=int(argument("seconds","30"))*1000000
  var sample_frame:=0
  while (sample_frame<frames if frames>0 else Time.get_ticks_usec()-start<budget_usec):
   sample_frame+=1
   await get_tree().process_frame
   await RenderingServer.frame_post_draw
   var now=Time.get_ticks_usec()
   if w.ended: break
   if phase=="front" and (not is_instance_valid(w.camera_target) or w.camera_target.hp<=0): follow_front(w)
   if now-start>=next_memory:
    next_memory+=10000000
    memory_samples.append({"seconds":(now-start)/1000000.0,"static_bytes":OS.get_static_memory_usage(),"nodes":Performance.get_monitor(Performance.OBJECT_NODE_COUNT),"resources":Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),"objects":Performance.get_monitor(Performance.OBJECT_COUNT),"texture_bytes":Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED),"pose_frames":preload("res://scripts/gm_visual.gd").pose_cache.size(),"cached_models":get_node("/root/Catalog").model_cache.size(),"atlas_pages":preload("res://scripts/rendering/unit_texture_atlas.gd").pages.size()})
    print("SAMPLE ",JSON.stringify(memory_samples.back()))
   if (sample_frame>60 if frames>0 else now-start>2000000):
    times.append((now-previous)/1000.0);calls.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME));physics.append(w.physics_usec/1000.0);ui.append(screen.process_usec/1000.0);gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(w.get_viewport().get_viewport_rid()));render_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(w.get_viewport().get_viewport_rid()));process_times.append(Performance.get_monitor(Performance.TIME_PROCESS)*1000)
   previous=now;projectiles=maxi(projectiles,w.projectiles.size());visible=maxi(visible,w.actors.filter(func(a):return a.presentation_active).size())
  var count=maxi(1,Engine.get_physics_frames()-ticks)
  for key in profiles:profiles[key]=(w.profile_totals[key]-profiles[key])/float(count)/1000.0
  var entry={"phase":phase,"window_size":[root.size.x,root.size.y],"native_motor":w.player.motor.native_kernel!=null,"seed":int(argument("seed","1818")),"memory":memory_samples,"kills":w.kills,"gauge":w.gauge.duplicate(),"simulated_seconds":w.elapsed-elapsed_start,"suspended":w.suspended,"ended":w.ended,"actors":w.actors.size(),"visible_peak":visible,"projectiles_peak":projectiles,"frame":stats(times),"physics":stats(physics),"ui_ms":stats(ui),"gpu_ms":stats(gpu),"render_cpu_ms":stats(render_cpu),"process_ms":stats(process_times),"player_hp":w.player.hp,"deploying":screen.deploying,"draw_calls":stats(calls),"physics_sections_ms":profiles}
  entry.map=session.city.id
  entry.world_viewport=w.get_viewport_rect().size
  entry.debugger_attached=EngineDebugger.is_active()
  entry.frame_cap=Engine.max_fps
  entry.render_driver=RenderingServer.get_current_rendering_driver_name()
  entry.physics_ticks=count
  entry.wall_seconds=(Time.get_ticks_usec()-start)/1000000.0
  entry.measured_fps=1000.0/entry.frame.mean if frames==0 and entry.frame.mean>0 else null
  var rigs := {}
  var loaded := 0
  var evaluated := 0
  for actor in w.actors:
   var rig=actor.visual.battle_rig
   if rig==null or rigs.has(rig):continue
   rigs[rig]=true
   loaded+=rig.offline_frames
   evaluated+=rig.evaluated_frames
  entry.motion={"packed_frames":loaded,"live_frames":evaluated,"native_query":w.projectile_system.native_query!=null,"native_trails":w.projectile_system.trails.get_script().resource_path.ends_with(".cs"),"native_layers":w.player.visual.native_layers!=null,"tracks":preload("res://scripts/core/battle_motion_archive.gd").loaded_tracks}
  entry.battle_backend={
   "motor": backend_name(w.player.motor.native_kernel),
   "rig": backend_name(w.player.visual.battle_rig.solver if w.player.visual.battle_rig != null else null),
   "layers": backend_name(w.player.visual.native_layers),
   "query": backend_name(w.projectile_system.native_query),
   "trails": backend_name(w.projectile_system.trails)}
  entry.frames_over_120hz=times.filter(func(ms):return ms>1000.0/120.0).size()
  entry.frames_over_60hz=times.filter(func(ms):return ms>1000.0/60.0).size()
  report.append(entry);print(JSON.stringify(entry))
  root.get_texture().get_image().save_png(argument("output","user://battle-benchmark")+"-"+phase+".png")
 FileAccess.open(argument("output","user://battle-benchmark")+".json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t"))
 get_tree().quit()
func argument(key: String, fallback: String) -> String:
 for value in OS.get_cmdline_user_args():
  if value.begins_with("--benchmark-"+key+"="): return value.get_slice("=",1)
 return fallback
func follow_front(w) -> void:
 var best:=INF
 for actor in w.actors:
  if actor.hp<=0 or actor.is_player:continue
  var distance:float=actor.position.distance_squared_to(Vector2(get_node("/root/Session").city.width,get_node("/root/Session").city.height)/2)
  if distance<best:best=distance;w.camera_target=actor
func stats(values):
 if values.is_empty():return {"mean":0,"p95":0,"samples":0}
 values.sort();var total=0.0
 for v in values:total+=v
 return {"mean":total/maxi(1,values.size()),"p95":values[int((values.size()-1)*.95)],"p99":values[int((values.size()-1)*.99)],"max":values.back(),"samples":values.size()}

func backend_name(instance) -> String:
 if instance == null: return "GDScript"
 var source: Script = instance.get_script()
 return "C#" if source != null and source.resource_path.ends_with(".cs") else "GDScript"
