extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func run():
 create_timer(60).timeout.connect(func():quit(2))
 root.size=Vector2i(1280,720)
 var s=root.get_node("Session");s.reset_formation();s.create_room();s.room.team_size=50;s.room.enemies=50
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false);w.ai_enabled=false
 w.camera.position=Vector2(4500,3000);w.camera.zoom=Vector2.ONE*0.6
 for i in range(w.actors.size()):
  var a=w.actors[i];a.awaiting_deployment=false;a.entry_remaining=0;a.position=Vector2(3800+i%10*140,2600+i/10*90);a.presentation_active=true;a.visible=true;a.visual.visible=true;a.visual.update_pose(0);a.reset_physics_interpolation()
 var shadow=w.get_children().filter(func(n):return n.get_script()==load("res://scripts/components/unit_shadows.gd"))[0]
 s.settings.shadows=true
 for i in range(5):await process_frame
 if DisplayServer.get_name()!="headless":await RenderingServer.frame_post_draw
 check(w.city.coverage_markers.size()==s.city.bases.size()+w.control_points.size(),"map objectives each own a cullable canvas")
 var counts:Dictionary={}
 for id in w.city.coverage_markers:counts[id]=w.city.coverage_markers[id].redraw_count
 for i in range(10):w.city._draw_coverage()
 check(w.city.coverage_markers.keys().all(func(id):return w.city.coverage_markers[id].redraw_count==counts[id]),"unchanged objectives do not regenerate draw commands")
 var base_id:String="hq-"+str(s.city.bases[0].id)
 w.city.buildings[base_id].hp-=1;w.city._draw_coverage()
 check(w.city.coverage_markers[base_id].redraw_count==counts[base_id]+1 and w.city.coverage_markers.keys().all(func(id):return id==base_id or w.city.coverage_markers[id].redraw_count==counts[id]),"HQ damage redraws only affected marker")
 check(shadow.detailed_units<=shadow.MAX_DETAILED_UNITS and shadow.simplified_units>0,"crowded scenes bound detailed shadows and retain small ground circles")
 check(shadow.submitted_layers<500,"100-unit shadow submissions remain bounded: "+str(shadow.submitted_layers))
 var fx=w.environment_fx
 s.settings.particles=true
 for actor in w.actors:actor.boosting=true;actor.elevation=1;actor.submerged=false;actor.in_space=false
 fx.step(0.12)
 check(fx.wakes.size()<=fx.MAX_WAKE_EMITTERS*2,"environment emission uses a bounded fair batch")
 for actor in w.actors:actor.boosting=false;actor.velocity=Vector2.ZERO
 fx.step(1)
 check(fx.wakes.is_empty(),"particles expire by birth time without per-frame age mutation")
 check(fx.wake_batch.get_instance_custom_data(0).r<0,"expired wake slots cannot reappear after the short GPU clock wraps")
 fx.clock=600.025
 var stale:Dictionary={}
 for i in range(fx.MAX_WAKES+1):
  var wake:Dictionary={"p":Vector2(4500,3000),"angle":0.0,"birth":fx.clock,"wet":false,"water":false}
  fx.append_wake(wake)
  if i==0:stale=wake
 fx.retire_wake(stale)
 check(fx.wake_batch.get_instance_custom_data(0).r>=0,"retiring an overwritten wake cannot clear its replacement from the same tick")
 check(fx.wake_batch.get_instance_custom_data(0).r<fx.GPU_TIME_PERIOD,"late-match wake timestamps remain in the precise short interval")
 fx.step(1);fx._process(0)
 check(fx.wake_batch.visible_instance_count==0,"wake expiry hides every retained instance after ring rollover")
 w.player.over_water=false;w.player.in_space=false;w.player.elevation=1;w.player.motor.tank=false
 w.propulsion_fx.burst(w.player,"boostStart")
 w.propulsion_fx._process(0)
 check(w.propulsion_fx.batch.visible_instance_count>0,"live burst submits only its occupied particle prefix")
 s.settings.particles=false;w.propulsion_fx._process(0)
 check(w.propulsion_fx.batch.visible_instance_count==0,"paused particle toggle hides retained instances immediately")
 s.settings.particles=true
 w.propulsion_fx.step(1);w.propulsion_fx._process(0)
 check(w.propulsion_fx.batch.get_instance_color(w.propulsion_fx.LIMIT).a==0,"expired burst slots are cleared before the GPU clock can wrap")
 s.settings.particles=true
 if DisplayServer.get_name()!="headless":
  await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/verification/render-budget-018.png")
 w.queue_free();await process_frame;await process_frame
 s.select_map("ORBITAL_FRONT_3BASE")
 var city=load("res://scripts/city_map.gd").new();root.add_child(city)
 check(city.get_children().filter(func(n):return str(n.name).begins_with("StarChunk_")).size()>1,"orbital stars use independently cullable chunks")
 city.queue_free();await process_frame
 print("RENDER BUDGET failures=",failures);quit(failures)
