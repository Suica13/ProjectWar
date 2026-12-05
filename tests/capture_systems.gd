extends SceneTree
var screen
func _initialize():call_deferred("run")
func capture(name):
 for i in range(6):
  screen.message_panel.hide();screen.world.suspended=false;screen._process(0.016)
  screen.hud.get_node("SystemStatus")._process(0)
  screen.world.combat_fx.queue_redraw();screen.world.system_ground_fx.queue_redraw()
  await process_frame
 await RenderingServer.frame_post_draw
 root.get_texture().get_image().save_png("res://artifacts/verification/system-"+name+".png")
 print("Captured ",name)
func run():
 root.size=Vector2i(1280,864)
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 screen.selection_remaining=0;screen._deploy();screen.intro_remaining=0;screen.set_process(false);screen.set_physics_process(false)
 var world=screen.world;world.set_physics_process(false);world.suspended=false
 var actor=world.player;world.actors[1].position=Vector2(8000,4000)
 for id in ["RX_79_BD_1","RX_80PR_GroundType","EMS_10"]:
  actor.configure(session.default_config(id));actor.entry_remaining=0;actor.invulnerable=0;actor.position=Vector2(1900,3400);actor.reset_physics_interpolation();world.camera.position=actor.position
  actor.order_system=true;actor.order_boost_system=false;actor.abilities.step(0.55)
  await capture(id+"-charge")
  actor.abilities.step(0.45);actor.order_system=false;actor.abilities.step(0.6);actor.visual.update_pose(0);actor.queue_redraw()
  await capture(id+"-start")
  actor.abilities.step(2);actor.visual.update_pose(0);await capture(id+"-active")
  if id=="RX_80PR_GroundType":
   actor.abilities.remaining=0;actor.abilities.step(0.01);actor.health.step(1.1);actor.abilities.cooldown=0;actor.order_boost_system=true;actor.abilities.step(1);actor.order_boost_system=false
   await capture("fullboost")
 screen.queue_free();await process_frame;await process_frame;quit()
