extends SceneTree
# Opt-in combat comparison: --900p --contact-rounds=7 [--cluster] [--night]
# Exclude the first round and the first two seconds of each interval. The
# normal spawn/contact smoke profile retains its original length and layout.
func _initialize(): call_deferred("run")
func run():
 var args := OS.get_cmdline_user_args()
 var rounds := 0
 var suffix := "latest"
 for arg in args:
  if arg.begins_with("--label="): suffix=arg.trim_prefix("--label=").validate_filename()
  if arg.begins_with("--contact-rounds="): rounds=clampi(arg.get_slice("=",1).to_int(),2,20)
 var cluster := rounds>0 and "--cluster" in args
 root.size=Vector2i(1600,900) if "--900p" in args else Vector2i(1280,720)
 if "--1080p" in OS.get_cmdline_user_args():root.size=Vector2i(1920,1080)
 if "--native-1080" in OS.get_cmdline_user_args():root.size=Vector2i(1920,1080);root.content_scale_factor=1.0
 DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
 Engine.max_fps=0
 seed(1818)
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=18;session.room.enemies=18;session.settings.particles=true;session.settings.shadows=true;session.settings.limitWorldPixels=false
 if rounds>0:
  session.city.timeOfDay="night" if "--night" in args else "day"
  session.city.timeMode="fixed"
  session.city.weather="snow" if "--night" in args else "clear"
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();screen.set_script(load("res://tests/profile_battle_screen.gd"));root.add_child(screen)
 screen.world.projectile_system.rng.seed=1818
 screen.selection_remaining=0;screen._deploy()
 for i in range(180):await physics_frame
 while screen.intro_remaining>0:await process_frame
 var w=screen.world
 w.player.invulnerable=10000 # Fixed observer: avoid death UI/camera changes during comparison.
 RenderingServer.viewport_set_measure_render_time(w.get_viewport().get_viewport_rid(),true)
 if "no-fx" in OS.get_cmdline_user_args():session.settings.particles=false
 if "--no-shadows" in OS.get_cmdline_user_args():session.settings.shadows=false
 var report=[]
 if rounds>0:
  DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
  Engine.max_fps=0
 var duration_usec := 24000000 if rounds>0 else 15000000
 var measured_frames := 0
 var measured_usec := 0
 for cycle in (rounds if rounds>0 else 2):
  var phase := "spawn" if rounds==0 and cycle==0 else "contact"
  if rounds>0:
   seed(1818+cycle)
   w.projectile_system.rng.seed=1818+cycle
  if phase=="contact":
   var used={}
   for i in range(w.actors.size()):
    var a=w.actors[i]
    if rounds>0:
     if a.hp<=0: continue
     a.hp=99999999 if cluster else a.attributes.hp
    var center=w.city.open_cell(Vector2(4200+a.team*650+(i%3)*90,2600+(i%6)*110))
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
  var times=[];var calls=[];var physics=[];var ui=[];var gpu=[];var render_cpu=[];var process_times=[];var start=Time.get_ticks_usec();var previous=start;var elapsed_start=w.elapsed;var profiles=w.profile_totals.duplicate();var ticks=Engine.get_physics_frames();var projectiles=0;var visible=0
  var inactive := 0
  var shown := 0
  var in_flight := 0
  while Time.get_ticks_usec()-start<duration_usec:
   await process_frame
   await RenderingServer.frame_post_draw
   var now=Time.get_ticks_usec()
   if now-start>2000000:
    if rounds>0:
     if w.suspended or w.ended: inactive+=1
     shown+=w.actors.filter(func(a):return a.presentation_active and a.hp>0).size()
     in_flight+=w.projectiles.size()
     if cycle>0:
      measured_frames+=1
      measured_usec+=now-previous
    times.append((now-previous)/1000.0);calls.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME));physics.append(w.physics_usec/1000.0);ui.append(screen.process_usec/1000.0);gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(w.get_viewport().get_viewport_rid()));render_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(w.get_viewport().get_viewport_rid()));process_times.append(Performance.get_monitor(Performance.TIME_PROCESS)*1000)
   previous=now;projectiles=maxi(projectiles,w.projectiles.size());visible=maxi(visible,w.actors.filter(func(a):return a.presentation_active).size())
  var count=maxi(1,Engine.get_physics_frames()-ticks)
  for key in profiles:profiles[key]=(w.profile_totals[key]-profiles[key])/float(count)/1000.0
  var entry={"phase":phase,"fixed_observer":true,"window":root.size,"world_viewport":w.get_viewport_rect().size,"snapshot_ms":stats(screen.snapshot_times) if not screen.snapshot_times.is_empty() else {},"particle_seed":1818,"simulated_seconds":w.elapsed-elapsed_start,"suspended":w.suspended,"ended":w.ended,"actors":w.actors.size(),"visible_peak":visible,"projectiles_peak":projectiles,"frame":stats(times),"physics":stats(physics),"ui_ms":stats(ui),"gpu_ms":stats(gpu),"render_cpu_ms":stats(render_cpu),"process_ms":stats(process_times),"player_hp":w.player.hp,"deploying":screen.deploying,"draw_calls":stats(calls),"physics_sections_ms":profiles}
  if rounds>0:
   if inactive or times.is_empty():
    push_error("Discarding comparison: simulation stopped or insufficient frame samples")
    quit(1)
    return
   entry["warmup"]=cycle==0
   entry["fps"]=1000.0/entry.frame.mean
   entry["avg_shots"]=float(in_flight)/times.size()
   entry["active"]=float(shown)/times.size()
   entry["sky"]=[screen.weather,screen.battle_clock.start_hour]
   entry["cluster"]=cluster
  report.append(entry);print(JSON.stringify(entry))
  if rounds>0 and cycle!=1:continue
  var shot_name := suffix+"-contact" if rounds>0 else phase
  root.get_texture().get_image().save_png("res://Tester/battle-18-"+shot_name+".png")
 if rounds>0:
  print("Battle comparison after warmup: ",measured_frames*1000000.0/measured_usec," FPS (",measured_frames," frames)")
 FileAccess.open("res://Tester/battle-18-"+suffix+".json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t"))
 screen.queue_free()
 # Allow the battle world and pooled render resources to exit before the renderer.
 await process_frame
 await process_frame
 quit()
func stats(values):
 values.sort();var total=0.0
 for v in values:total+=v
 return {"mean":total/maxi(1,values.size()),"p95":values[int((values.size()-1)*.95)],"samples":values.size()}
