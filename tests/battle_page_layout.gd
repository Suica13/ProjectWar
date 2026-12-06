extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var menu=load("res://scenes/main_menu/menu.tscn").instantiate();root.add_child(menu);menu._launch_battle()
 var screen=menu.battle_screen;screen.world.set_physics_process(false)
 for resolution in [Vector2i(1920,1080),Vector2i(2560,1440),Vector2i(2400,1080),Vector2i(1280,720)]:
  root.size=resolution
  for frame in range(3):await process_frame
  screen._layout()
  await process_frame
  if "--capture" in OS.get_cmdline_user_args():
   await RenderingServer.frame_post_draw
   root.get_texture().get_image().save_png("res://Tester/deployment-%d.png"%resolution.x)
  var viewport:Vector2=screen.get_viewport_rect().size
  for page in [screen.deployment,screen.tactical]:
   var rect:Rect2=page.get_global_rect()
   var ok:bool=rect.size.x>viewport.x*0.90 and rect.size.y>viewport.y*0.90 and rect.end.x<=viewport.x+1 and rect.end.y<=viewport.y+1
   print("PAGE ",resolution," ",page.name," ",rect," viewport ",viewport," PASS" if ok else " FAIL")
   if not ok:failures+=1
 screen.touch_mode=true
 screen.deploying=false
 root.size=Vector2i(2400,1080)
 for frame in range(3):await process_frame
 screen._layout()
 await process_frame
 var radar:Control=screen.hud.get_node("Radar")
 var tools:Control=screen.hud.get_node("MobileMapTools")
 var slider:HSlider=screen.hud.get_node("MobileMapTools/Column/Zoom")
 var button:Button=screen.hud.get_node("MobileMapTools/Column/Return")
 var placement_ok:bool=tools.visible and tools.get_global_rect().position.x>=radar.get_global_rect().end.x and button.get_global_rect().end.x<=screen.get_viewport_rect().size.x
 print("MOBILE MAP TOOLS placement ","PASS" if placement_ok else "FAIL")
 if not placement_ok:failures+=1
 screen._set_mobile_zoom(slider.get_global_rect().end)
 var zoom_ok:bool=absf(screen.zoom_level-1.5)<0.01
 print("MOBILE MAP TOOLS drag zoom ","PASS" if zoom_ok else "FAIL")
 if not zoom_ok:failures+=1
 screen.zoom_level=0.4;screen._process(0.016)
 var expected_span:float=screen.get_viewport_rect().size.x*screen.view_shrink/(0.4*screen.altitude_zoom)
 var span_ok:bool=absf(radar.radar_world_span-expected_span)<1.0
 print("RADAR farthest view ","PASS" if span_ok else "FAIL")
 if not span_ok:failures+=1
 print("PAGE LAYOUT failures=",failures)
 menu.queue_free();await process_frame;quit(failures)
