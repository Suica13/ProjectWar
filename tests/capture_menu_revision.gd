extends SceneTree
var menu
func _initialize(): call_deferred("run")
func capture(name: String):
 for i in range(6): await process_frame
 await RenderingServer.frame_post_draw
 root.get_texture().get_image().save_png("res://artifacts/verification/revised-" + name + ".png")
 print("Captured ", name)
func run():
 root.size = Vector2i(1280, 900)
 var session = root.get_node("Session"); session.reset_formation()
 menu = load("res://scenes/main_menu/menu.tscn").instantiate(); root.add_child(menu)
 menu.show_section("base"); menu.show_page("facilities"); await capture("facilities")
 menu.show_page("formation"); await capture("formation")
 menu.pages.custom_slot = 2; menu.show_page("customize"); await capture("custom-basic")
 var custom = menu.page_content.get_child(0)
 custom.select_info(1); custom.select_equipment(1); await capture("custom-performance")
 custom.select_info(2); await capture("custom-bonuses")
 root.size = Vector2i(1280, 720); menu._update_scale(); await capture("custom-720")
 menu.show_page("formation"); await capture("formation-720")
 menu.queue_free(); await process_frame; await process_frame; quit()