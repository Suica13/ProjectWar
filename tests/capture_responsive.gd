extends SceneTree
func _initialize(): call_deferred("run")
func capture(file: String):
	for i in range(30): await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://Tester/"+file+".png")
func run():
	DirAccess.make_dir_recursive_absolute("res://Tester")
	var session=root.get_node("Session");session.reset_formation();session.create_room()
	root.size=Vector2i(2400,1080)
	var menu=load("res://scenes/main_menu/menu.tscn").instantiate();root.add_child(menu)
	menu.show_section("base");menu.show_page("formation");await capture("phone-formation")
	menu.open_settings();await capture("phone-settings");menu.get_node("Settings").queue_free()
	menu.queue_free();await process_frame
	session.room.team_size=1;session.room.enemies=1;session.room.faction=false
	var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
	screen.world.set_physics_process(false)
	await capture("phone-deployment")
	screen.selection_remaining=0;screen._deploy();screen._process(5);screen.touch_mode=true
	await capture("phone-hud")
	screen.queue_free();await process_frame;quit()
