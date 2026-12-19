extends SceneTree
func _initialize():call_deferred("run")
func run():
 create_timer(20).timeout.connect(func():quit(1))
 root.size=Vector2i(1280,720)
 var s=root.get_node("Session");s.reset_formation();s.create_room();s.room.team_size=1;s.room.enemies=0;s.settings.particles=true
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen);screen.set_process(false);screen.set_physics_process(false)
 var w=screen.world;w.set_physics_process(false);w.suspended=false;w.city.hide();w.combat_fx.hide();w.environment_fx.hide()
 var a=w.player;a.position=Vector2(300,300);a.presentation_active=true;a.submerged=false;a.over_water=false;a.in_space=false;a.hp=a.attributes.hp;a.hide();w.camera.position=a.position
 var fx=w.propulsion_fx;fx.set_process(false);fx.jet_drawer.hide();fx.burst(a,"landing",89.0);fx._process(0);fx.effect_clock=0.18;fx.particle_material.set_shader_parameter("simulation_time",fx.effect_clock);fx.queue_redraw()
 for i in range(6):screen.message_panel.hide();await process_frame
 await RenderingServer.frame_post_draw
 var image=screen.get_node("WorldView/WorldViewport").get_texture().get_image()
 image.save_png("res://artifacts/verification/propulsion-pixels.png")
 var colored:=0
 for y in range(image.get_height()):
  for x in range(image.get_width()):
   var c=image.get_pixel(x,y)
   if c.r>0.3 and c.g>0.15 and c.b<c.r*0.85:colored+=1
 print("PROPULSION VISIBLE PIXELS=",colored)
 screen.queue_free();await process_frame;quit(0 if colored>50 else 1)
