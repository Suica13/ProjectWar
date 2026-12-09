extends SceneTree
func _initialize():call_deferred("run")
func summary(values:Array)->Dictionary:
 values.sort();var total:=0.0
 for value in values:total+=value
 return {"mean":total/maxi(1,values.size()),"p95":values[int((values.size()-1)*0.95)] if not values.is_empty() else 0,"samples":values.size()}
func run():
 create_timer(120).timeout.connect(func():quit(2))
 root.size=Vector2i(1280,720);DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED);Engine.max_fps=0
 var s=root.get_node("Session");s.reset_formation();s.create_room();s.room.team_size=50;s.room.enemies=50
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false);w.ai_enabled=false
 w.camera.position=Vector2(4500,3000);w.camera.zoom=Vector2.ONE*0.6
 for i in range(w.actors.size()):
  var a=w.actors[i];a.awaiting_deployment=false;a.entry_remaining=0;a.position=Vector2(3800+i%10*140,2600+i/10*90);a.presentation_active=true;a.visible=true;a.visual.visible=true;a.visual.update_pose(0);a.reset_physics_interpolation()
 var shadow=w.get_children().filter(func(n):return n.get_script()==load("res://scripts/components/unit_shadows.gd"))[0]
 shadow.set_process(false);s.settings.shadows=true
 var report:Array=[]
 for detailed in [true,false,true,false]:
  shadow.detail_limit=100 if detailed else shadow.MAX_DETAILED_UNITS
  shadow.detail_distance=10000 if detailed else shadow.DETAIL_DISTANCE
  var frames:Array=[];var paint:Array=[];var draws:Array=[];var layers:Array=[]
  for i in range(480):
   var start:=Time.get_ticks_usec()
   shadow._process(1.0/30)
   await process_frame;await RenderingServer.frame_post_draw
   if i<60:continue
   frames.append((Time.get_ticks_usec()-start)/1000.0);paint.append(shadow.paint_usec/1000.0);draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME));layers.append(shadow.submitted_layers)
  var entry:Dictionary={"all_detailed":detailed,"frame_ms":summary(frames),"shadow_submission_ms":summary(paint),"draw_calls":summary(draws),"shadow_layers":summary(layers)}
  report.append(entry);print(JSON.stringify(entry))
 FileAccess.open("res://artifacts/verification/shadow-cost-018.json",FileAccess.WRITE).store_string(JSON.stringify(report,"  "))
 w.queue_free();await process_frame;await process_frame
 var orbit=load("res://scripts/maps/orbital_terrain.gd");s.select_map("ORBITAL_FRONT_3BASE")
 var map_report:Array=[]
 for chunked in [false,true]:
  var canvas:=Node2D.new();root.add_child(canvas)
  var camera:=Camera2D.new();camera.process_callback=Camera2D.CAMERA2D_PROCESS_PHYSICS;canvas.add_child(camera);camera.position=Vector2(s.city.width,s.city.height)/2;camera.zoom=Vector2.ONE
  if chunked:orbit.build_chunks(canvas,s.city)
  else:canvas.draw.connect(func():orbit.paint(canvas,s.city));canvas.queue_redraw()
  var primitives:Array=[];var times:Array=[]
  for i in range(240):
   var start:=Time.get_ticks_usec()
   await process_frame;await RenderingServer.frame_post_draw
   if i>=60:primitives.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME));times.append((Time.get_ticks_usec()-start)/1000.0)
  var entry:Dictionary={"chunked":chunked,"primitives":summary(primitives),"frame_ms":summary(times)}
  map_report.append(entry);print(JSON.stringify(entry))
  canvas.queue_free();await process_frame;await process_frame
 FileAccess.open("res://artifacts/verification/map-chunk-cost-018.json",FileAccess.WRITE).store_string(JSON.stringify(map_report,"  "))
 quit()
