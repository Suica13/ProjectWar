extends SceneTree
func _initialize():call_deferred("run")
func capture(file:String):
 for i in range(10):await process_frame
 await RenderingServer.frame_post_draw
 root.get_texture().get_image().save_png("res://artifacts/verification/"+file+".png")
func run():
 root.size=Vector2i(1600,900)
 var session=root.get_node("Session");session.reset_formation();session.formation[1]=session.default_config("RX_75R");session.formation[3]=session.default_config("RMV_1")
 var menu=load("res://scenes/main_menu/menu.tscn").instantiate();root.add_child(menu);menu.show_section("base");menu.show_page("formation")
 await capture("formation-014")
 menu.queue_free();await process_frame
 session.create_room();session.room.team_size=1;session.room.enemies=1;session.room.faction=false
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 screen.selection_remaining=0;screen._deploy();screen._process(5);screen.world.set_physics_process(false);screen.set_physics_process(false)
 await capture("hud-014")
 screen.world.gauge=[1254,0];screen.world.finish_match()
 var ending=screen.hud.get_node("BattleResult");ending.set_process(false);ending.advance(0.8)
 await capture("victory-014")
 ending.advance(4);await capture("result-014")
 screen.queue_free();await process_frame;quit()
