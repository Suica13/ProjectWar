extends SceneTree
func _initialize():call_deferred("run")
func run():
 root.size=Vector2i(1000,600)
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=2;session.room.enemies=2;session.settings.shadows=true
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false)
 var center=Vector2(4200,2600)
 w.camera.position=center;w.camera.zoom=Vector2.ONE*1.6
 for i in range(4):
  var a=w.actors[i];a.configure({"unit":"RGM_79","kit":"machine_gun" if i%2==0 else "bazooka","enabled":true})
  a.position=center+Vector2(-160+(i%2)*320,-100+(i/2)*200);a.facing=-0.8+i*0.5;a.elevation=30 if i>=2 else 1;a.visual.position.y=-a.elevation;a.visual.rotation=a.facing
  a.awaiting_deployment=false;a.presentation_active=true;a.visible=true
  a.visual.weapon_slot=3 if i%2==0 else 4;a.visual.update_pose(0);a.invulnerable=0;a.queue_redraw()
 for i in range(10):await create_timer(1.0/60).timeout
 await RenderingServer.frame_post_draw
 root.get_texture().get_image().save_png("res://artifacts/verification/unit-projection.png")
 for a in w.actors:a.visual.hide()
 for i in range(5):await create_timer(1.0/60).timeout
 await RenderingServer.frame_post_draw
 root.get_texture().get_image().save_png("res://artifacts/verification/unit-projection-mask.png")
 for a in w.actors:a.visual.show()
 for child in w.get_children():
  if child.get_script()==load("res://scripts/components/unit_shadows.gd"):child.detail_limit=0
 for i in range(5):await create_timer(1.0/60).timeout
 await RenderingServer.frame_post_draw
 root.get_texture().get_image().save_png("res://artifacts/verification/unit-small-round-shadows.png")
 for a in w.actors:a.visual.hide()
 for i in range(5):await create_timer(1.0/60).timeout
 await RenderingServer.frame_post_draw
 root.get_texture().get_image().save_png("res://artifacts/verification/unit-small-round-shadow-mask.png")
 quit()
