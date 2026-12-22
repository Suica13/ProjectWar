extends SceneTree

func _initialize() -> void:
	call_deferred("run")

func capture(name: String) -> void:
	for unused in range(4):
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png("res://artifacts/verification/" + name + ".png")
	print("Captured ", name)

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	var menu = load("res://scenes/main_menu/menu.tscn").instantiate()
	root.add_child(menu)
	await capture("lobby")
	menu.open_settings()
	var settings = menu.get_child(menu.get_child_count() - 1)
	await capture("settings")
	settings.get_node("Panel/Column/Tabs").current_tab = 1
	await capture("settings-audio")
	settings.queue_free(); await process_frame
	menu.show_section("base")
	menu.show_page("formation")
	await capture("formation")
	menu.show_page("customize")
	await capture("customize")
	session.create_room()
	menu.show_section("lobby")
	menu.show_page("room")
	await capture("room-50v50")
	session.room.ready = true
	await menu.start_battle()
	await capture("deployment")
	menu.battle_screen.selection_remaining = 0
	menu.battle_screen._deploy()
	menu.battle_screen.intro_remaining = 0
	menu.battle_screen.world.suspended = false
	var world = menu.battle_screen.world
	world.player.position = world.city.open_position(Vector2(4200, 3000))
	world.player.invulnerable = 999
	world.player.is_player = false
	menu.battle_screen.set_physics_process(false)
	for unused in range(600):
		await physics_frame
	world.suspended = true
	await capture("battle-50v50")
	menu.battle_screen._toggle_map(); await capture("tactical-map"); menu.battle_screen._toggle_map()
	menu.battle_screen.touch_mode = true
	menu.battle_screen.hud.queue_redraw()
	root.size = Vector2i(1440, 720)
	await capture("battle-touch")
	menu.queue_free()
	await process_frame
	await process_frame
	quit()
