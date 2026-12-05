extends SceneTree
func _initialize(): call_deferred("run")
func run():
 root.size=Vector2i(1280,720)
 DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
 Engine.max_fps=0
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=50;session.room.enemies=50
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world);world.set_physics_process(false)
 world.camera.position=Vector2(4500,3000);world.camera.zoom=Vector2.ONE*0.6
 for i in range(world.actors.size()):
  var a=world.actors[i];a.position=Vector2(3800+(i%10)*140,2600+(i/10)*90);a.presentation_active=true;a.boosting=true;a.elevation=4;a.velocity=Vector2(220,0);a.visual.boosting=true;a.visual.update_pose(0.016);a.reset_physics_interpolation()
 if "wet" in OS.get_cmdline_user_args():
  for a in world.actors:a.submerged=true;a.over_water=true
 var report=[]
 for enabled in [false,true]:
  session.settings.particles=enabled
  var times=[];var calls=[]
  for frame in range(240):
   var started=Time.get_ticks_usec()
   world.propulsion_fx.step(1.0/60);world.environment_fx.step(1.0/60);world.blade_trails.step(1.0/60)
   if frame%30==0:
    for a in world.actors:world.propulsion_fx.burst(a,"boostStart")
   await process_frame
   await RenderingServer.frame_post_draw
   if frame>=60:times.append((Time.get_ticks_usec()-started)/1000.0);calls.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
  times.sort();var sum=0.0;var draw=0.0
  for t in times:sum+=t
  for c in calls:draw+=c
  var entry={"particles":enabled,"mean_ms":sum/times.size(),"p95_ms":times[int(times.size()*0.95)],"draw_calls":draw/calls.size(),"trails":world.propulsion_fx.trails.size(),"wakes":world.environment_fx.wakes.size()}
  report.append(entry);print(JSON.stringify(entry))
  if enabled:root.get_texture().get_image().save_png("res://artifacts/verification/particle-profile.png")
 var suffix=OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else "latest"
 FileAccess.open("res://artifacts/verification/particle-profile-"+suffix+".json",FileAccess.WRITE).store_string(JSON.stringify(report))
 quit()
