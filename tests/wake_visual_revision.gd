extends SceneTree
# Compare identical frozen particles, including asymmetric arcs and rotations.
func _initialize():call_deferred("run")
func run():
 create_timer(30).timeout.connect(func():quit(2))
 root.size=Vector2i(960,640);root.content_scale_size=Vector2i.ZERO;root.content_scale_factor=1.0
 var capture_clock:=10.0
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with("--clock="):capture_clock=float(arg.trim_prefix("--clock="))
 root.get_node("Session").settings.particles=true
 var world=load("res://scripts/battle_world.gd").new()
 var fx=load("res://scripts/components/environment_effects.gd").new()
 fx.world=world;root.add_child(fx);fx.set_process(false);fx.clock=capture_clock
 for kind in range(3):
  for age_index in range(4):
   for rotation in range(2):
    fx.append_wake({"p":Vector2(100+age_index*220,65+kind*200+rotation*80),"angle":rotation*1.1,"birth":capture_clock-[0.05,0.2,0.4,0.65][age_index],"wet":kind==1,"water":kind==2})
 fx._process(0)
 var legacy=load("res://tests/legacy_wake_painter.gd").new();legacy.fx=fx;fx.add_child(legacy)
 var captures:Array[Image]=[]
 var backend:=RenderingServer.get_current_rendering_method()+"-"+str(int(capture_clock))
 for cpu in [true,false]:
  legacy.visible=cpu;fx.wake_node.visible=not cpu;legacy.queue_redraw()
  for frame in range(3):await process_frame;await RenderingServer.frame_post_draw
  var capture:=root.get_texture().get_image();captures.append(capture)
  capture.save_png("res://artifacts/verification/wake-parity-"+backend+("-cpu.png" if cpu else "-gpu.png"))
 var total:=0.0;var peak:=0.0;var changed:=0;var samples:=0;var energy:=0.0
 var background:=captures[0].get_pixel(0,0)
 for y in range(captures[0].get_height()):
  for x in range(captures[0].get_width()):
   var a:=captures[0].get_pixel(x,y);var b:=captures[1].get_pixel(x,y)
   var error:=maxf(absf(a.r-b.r),maxf(absf(a.g-b.g),absf(a.b-b.b)))
   energy+=maxf(absf(a.r-background.r),maxf(absf(a.g-background.g),absf(a.b-background.b)))
   total+=error;peak=maxf(peak,error);samples+=1
   if error>0.04:changed+=1
 var report:={"simulation_time":capture_clock,"relative_signal_error":total/maxf(0.001,energy),"renderer":backend,"mean_channel_error":total/samples,"peak_channel_error":peak,"pixels_over_004":changed,"samples":samples}
 print("WAKE PARITY ",JSON.stringify(report))
 FileAccess.open("res://artifacts/verification/wake-parity-"+backend+".json",FileAccess.WRITE).store_string(JSON.stringify(report,"  "))
 fx.queue_free();await process_frame;await process_frame;world.free()
 quit(1 if energy<1 or total/maxf(0.001,energy)>0.2 or changed>600 or total/samples>0.001 else 0)
