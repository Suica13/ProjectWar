extends SceneTree
func _initialize(): call_deferred("run")
func run():
 root.size=Vector2i(1280,864)
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=3;session.room.enemies=3
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 screen.set_process(false);screen.set_physics_process(false);screen.world.set_physics_process(false)
 screen.selection_remaining=0;screen._deploy();screen._process(0.45)
 await capture("drop",screen)
 screen._process(2);screen._combat_event(screen.world.player,"daze",{});screen._process(0.1)
 screen._kill_feed(screen.world.actors[1],screen.world.player)
 screen._combat_event(screen.world.player,"killScore",{"score":500});screen._process(0.1)
 await capture("hud",screen)
 screen.world.player.ammo[screen.world.player.slot]=0
 screen._combat_event(screen.world.player,"empty",{});screen._process(0.1)
 await capture("empty",screen)
 screen._combat_event(screen.world.player,"stagger",{});screen._process(0.1)
 await capture("stagger",screen)
 screen.world.player.secondary_slot=-1;screen._process(0.2)
 await capture("no-secondary",screen)
 screen.queue_free();await process_frame;quit()
func capture(name,screen):
 for i in range(8):await process_frame
 await RenderingServer.frame_post_draw
 root.get_texture().get_image().save_png("res://artifacts/verification/battle-feedback-"+name+".png")
 print("CAPTURE ",name)
