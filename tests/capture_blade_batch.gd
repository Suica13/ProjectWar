extends SceneTree
func _initialize():call_deferred("run")
func run():
 root.size=Vector2i(800,600)
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1;session.settings.particles=true
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world);world.set_physics_process(false)
 var a=world.player;a.configure(session.default_config("RGM_79_G"));a.position=Vector2(4500,3000);a.slot=0;a.set_deployment_pending(false);a.entry_remaining=0;a.invulnerable=0
 world.camera.position=a.position;world.camera.zoom=Vector2.ONE*2
 a.arsenal._begin_melee(0,0)
 a.visual.weapon_slot=0
 for i in range(25):
  a.arsenal._step_melee(1.0/60);a.visual.update_pose(1.0/60);world.blade_trails.step(1.0/60)
  await process_frame
 await RenderingServer.frame_post_draw
 print("BLADE batch triangles=",world.blade_trails.submitted_triangles," records=",world.blade_trails.records.size())
 var folder="res://artifacts/verification"
 DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
 var saved=root.get_texture().get_image().save_png(folder+"/blade-batch.png")
 var drawn=a.visual.is_visible_in_tree() and world.blade_trails.submitted_triangles>0
 world.blade_trails.records.clear()
 world.blade_trails.queue_redraw()
 await process_frame
 await RenderingServer.frame_post_draw
 quit(0 if saved==OK and drawn and world.blade_trails.submitted_triangles==0 else 1)
