extends SceneTree
var menu
func _initialize(): call_deferred("run")
func capture(name):
 for i in range(8): await process_frame
 await RenderingServer.frame_post_draw
 root.get_texture().get_image().save_png("res://artifacts/verification/room-" + name + ".png")
 print("Captured ", name)
func run():
 root.size = Vector2i(1380, 870)
 var session = root.get_node("Session"); session.reset_formation(); session.create_room()
 menu = load("res://scenes/main_menu/menu.tscn").instantiate(); root.add_child(menu)
 menu.show_page("room"); var room = menu.page_content.get_child(0)
 room.remove_all_ai(); await capture("empty")
 session.room.capacity = 18; session.set_room_count(0, 18); session.set_room_count(1, 18); room.refresh(); await capture("full-18")
 session.room.capacity = 50; session.set_room_count(0, 50); session.set_room_count(1, 50); room.refresh(); await capture("full-50")
 menu.show_section("base"); menu.show_page("formation")
 var option = menu.page_content.find_child("Faction", true, false); await process_frame; await process_frame
 var click = InputEventMouseButton.new(); click.button_index = MOUSE_BUTTON_LEFT; click.position = option.get_global_rect().get_center(); click.pressed = true; root.push_input(click, true)
 click = click.duplicate(); click.pressed = false; root.push_input(click, true)
 await capture("factions"); option.get_popup().hide()
 session.room.ready = true; await menu.start_battle()
 menu.battle_screen.set_physics_process(false); menu.battle_screen.selection_remaining = 8; menu.battle_screen._update_deployment()
 await capture("deployment")
 root.size = Vector2i(1280, 720); await capture("deployment-720")
 menu.queue_free(); await process_frame; await process_frame; quit()