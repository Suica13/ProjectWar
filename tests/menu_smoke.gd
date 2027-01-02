extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var menu = load("res://scenes/main_menu/menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	for section in menu.SECTIONS:
		menu.show_section(section)
		for entry in menu.SECTIONS[section].pages:
			menu.page_buttons[entry[0]].pressed.emit()
			assert(menu.current_page == entry[0])
			assert(menu.content_title.text == entry[1])
			assert(menu.page_buttons[entry[0]].button_pressed)
	menu.show_section("base")
	menu.show_page("warehouse")
	menu.show_section("catalog")
	menu.show_section("base")
	assert(menu.current_page == "warehouse")
	menu._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	assert(menu.current_section == "lobby")
	assert(not menu.primary_buttons.contact.disabled)
	var news = menu.find_child("Update68_0", true, false)
	assert(news != null and news.text.contains("0.1.68"))
	for dimensions in [Vector2i(1280, 720), Vector2i(800, 450), Vector2i(480, 800), Vector2i(2400, 1080)]:
		root.size = dimensions
		menu._update_scale()
		await process_frame
		await process_frame
		menu._adapt_layout()
		await process_frame
		assert(menu.body.vertical == (menu.size.x < 700))
		assert(menu.content_title.get_global_rect().end.x <= menu.size.x)
		assert(menu.content_title.get_global_rect().end.y <= menu.size.y)
		for button in menu.primary_buttons.values():
			assert(button.size.y >= 52)
			assert(button.get_global_rect().end.x <= menu.size.x)
		print("Layout OK: ", dimensions, " logical: ", menu.size)
	print("PASS: navigation, selection, page memory, back navigation and four viewport sizes")
	quit()
