extends SceneTree
func _initialize():call_deferred("run")
func run():
 root.size=Vector2i(960,640)
 var s=root.get_node("Session");s.reset_formation();s.create_room();s.room.team_size=1;s.room.enemies=1;s.settings.particles=true
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false)
 var a=w.player;a.position=Vector2(4300,3000);a.facing=-0.25;a.presentation_active=true;a.order_move=Vector2.RIGHT;a.order_boost=true;a.velocity=Vector2(100,0)
 w.camera.position=a.position;w.camera.zoom=Vector2.ONE*3.0;w.actors[1].hide();w.actors[1].presentation_active=false
 a.visual.boosting=true;a.visual.moving=true;a.visual.rotation=a.facing;a.visual.clock=0.4;a.visual.update_pose(0)
 for red in [false,true]:
  a.abilities.active={"type":"overboost"} if red else {};w.elapsed=1.0
  for i in range(15):
   w.propulsion_fx.step(1.0/60)
   await process_frame;await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/verification/procedural-thruster-"+("red" if red else "blue")+".png")
 quit()
