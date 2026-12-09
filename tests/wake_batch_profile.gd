extends SceneTree
func _initialize():call_deferred("run")
func stats(values:Array)->Dictionary:
 values.sort();var sum:=0.0
 for value in values:sum+=value
 return {"mean":sum/maxi(1,values.size()),"p95":values[int((values.size()-1)*0.95)]}
func run():
 create_timer(120).timeout.connect(func():quit(2))
 root.size=Vector2i(1280,720);DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED);Engine.max_fps=0
 var s=root.get_node("Session");s.reset_formation();s.create_room();s.room.team_size=50;s.room.enemies=50;s.settings.particles=true;s.settings.shadows=false
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false);w.ai_enabled=false
 w.camera.position=Vector2(4500,3000);w.camera.zoom=Vector2.ONE*0.6
 for i in range(w.actors.size()):
  var a=w.actors[i];a.position=Vector2(3800+i%10*140,2600+i/10*90);a.presentation_active=true;a.boosting=true;a.elevation=1;a.velocity=Vector2(220,0);a.reset_physics_interpolation()
 var fx=w.environment_fx;fx.set_process(false)
 var legacy=load("res://tests/legacy_wake_painter.gd").new();legacy.fx=fx;fx.add_child(legacy)
 var report:Array=[]
 var backend:=RenderingServer.get_current_rendering_method()
 for wet in [false,true]:
  for a in w.actors:a.submerged=wet;a.over_water=wet
  for cpu in [true,false,true,false]:
   var times:Array=[];var draws:Array=[];var primitives:Array=[]
   for frame in range(300):
    var start:=Time.get_ticks_usec()
    var batch:MultiMesh=fx.wake_batch
    if cpu:fx.wake_batch=null
    fx.step(1.0/60)
    fx.wake_batch=batch;fx._process(0)
    legacy.visible=cpu;fx.wake_node.visible=not cpu
    if cpu:legacy.queue_redraw()
    await process_frame;await RenderingServer.frame_post_draw
    if frame>=60:
     times.append((Time.get_ticks_usec()-start)/1000.0);draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME));primitives.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
   var entry:Dictionary={"wet":wet,"cpu_painter":cpu,"frame_ms":stats(times),"draw_calls":stats(draws),"primitives":stats(primitives),"wakes":fx.wakes.size()}
   report.append(entry);print(JSON.stringify(entry))
   root.get_texture().get_image().save_png("res://artifacts/verification/wakes-"+backend+"-"+("wet" if wet else "dry")+("-cpu.png" if cpu else "-gpu.png"))
 FileAccess.open("res://artifacts/verification/wake-batch-cost-018-"+backend+".json",FileAccess.WRITE).store_string(JSON.stringify(report,"  "))
 w.queue_free();await process_frame;await process_frame;quit()
