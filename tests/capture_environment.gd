extends SceneTree
var screen
func _initialize(): call_deferred("run")
func capture(name):
 for i in range(8):
  screen.message_panel.hide();screen.world.suspended=false;screen._process(0.016)
  await process_frame
 await RenderingServer.frame_post_draw
 root.get_texture().get_image().save_png("res://artifacts/verification/environment-"+name+".png")
 print("Captured ",name)
func run():
 root.size=Vector2i(1280,864)
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 for id in ["DENSE_FOREST","DOANS_ISLAND","ORBITAL_FRONT_3BASE"]:
  session.select_map(id)
  screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
  screen.set_process(false);screen.set_physics_process(false);screen.world.set_physics_process(false)
  screen.selection_remaining=0;screen._deploy();screen.intro_remaining=0;screen.world.suspended=false
  var world=screen.world;var a=world.player;var b=world.actors[1]
  for actor in [a,b]:actor.entry_remaining=0;actor.Entry.reset(actor);actor.invulnerable=0
  screen._toggle_map();root.get_node("MapCache").refresh();await capture(id+"-map");screen._toggle_map()
  if id=="DOANS_ISLAND":
   a.position=Vector2(5000,2000);b.position=a.position+Vector2(180,60)
   a.elevation=-15;a.submerged=true;a.over_water=true;b.elevation=1;b.submerged=false
   a.boosting=true;a.velocity=Vector2(220,0)
   for i in range(15):world.propulsion_fx.step(0.016);world.environment_fx.step(0.016)
   b.silhouette=true;b.visual.modulate=Color.BLACK;b.queue_redraw();world.camera.position=a.position;a.reset_physics_interpolation();b.reset_physics_interpolation()
   world.environment_fx.splash(a.position);await capture("underwater")
   a.elevation=1;a.submerged=false;b.submerged=true;b.elevation=-15
   a.queue_redraw();b.queue_redraw();await capture("surface")
   a.position=Vector2(5500,4000);b.position=a.position+Vector2(180,60);world.camera.position=a.position;a.reset_physics_interpolation();b.reset_physics_interpolation();a.elevation=40;a.boosting=false;a.velocity=Vector2(320,0);b.submerged=false;b.silhouette=false;b.visual.modulate=Color.WHITE
   for i in range(10):world.environment_fx.step(0.016)
   await capture("clouds")
  screen.queue_free();await process_frame;await process_frame
 quit()
