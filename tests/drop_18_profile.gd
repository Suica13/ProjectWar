extends SceneTree
func _initialize(): call_deferred("run")
func stats(values):
 values.sort(); var total = 0.0
 for v in values: total += v
 return {"mean_ms":total/maxi(1,values.size()),"p95_ms":values[int((values.size()-1)*.95)],"max_ms":values[-1],"samples":values.size()}
func run():
 root.size = Vector2i(1280,720); DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED); Engine.max_fps = 0
 var session = root.get_node("Session"); var report = []
 for iteration in range(3):
  seed(1818); session.reset_formation(); session.create_room(); session.room.team_size=18; session.room.enemies=18
  session.settings.particles=true; session.settings.shadows=true; session.settings.limitWorldPixels=false
  var screen=load("res://scenes/battle/battle_screen.tscn").instantiate(); screen.set_script(load("res://tests/profile_battle_screen.gd")); root.add_child(screen)
  screen.selection_remaining=0; screen._deploy()
  var w=screen.world; var times=[]; var landing=[]; var visible=0; var previous=Time.get_ticks_usec(); var start=previous
  while Time.get_ticks_usec()-start < 4000000:
   await process_frame
   await RenderingServer.frame_post_draw
   var now=Time.get_ticks_usec()
   if screen.intro_remaining > 0: times.append((now-previous)/1000.0)
   else: landing.append((now-previous)/1000.0)
   previous=now; visible=maxi(visible,w.actors.filter(func(a):return a.presentation_active).size())
  report.append({"run":iteration,"drop":stats(times),"landing":stats(landing),"visible_peak":visible,"actors":w.actors.size()})
  print(JSON.stringify(report[-1])); screen.queue_free(); await process_frame
 var suffix=OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else "latest"
 FileAccess.open("res://artifacts/verification/drop-18-"+suffix+".json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t"))
 quit()
