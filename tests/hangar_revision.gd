extends SceneTree
var failures := 0
var checks := 0
func check(value, message: String):
	checks += 1
	if not value: failures += 1; push_error(message)
func _initialize(): call_deferred("run")
func settle():
	for i in range(8): await process_frame
	if DisplayServer.get_name() != "headless": await create_timer(0.25).timeout
func run():
	var session = root.get_node("Session")
	session.save_path = "user://hangar_revision_test.json"; session.reset_formation(); session.room = {}; session.hangar_units = []; session.save_profile()
	root.size = Vector2i(1280,720)
	var menu = load("res://scenes/main_menu/menu.tscn").instantiate(); root.add_child(menu)
	menu.show_section("base"); menu.show_page("formation"); await settle()
	var formation = menu.pages.active_nodes[0]
	check(not formation.has_node("Body/UnitBrowser"), "no right unit browser")
	check(formation.get_node("Body/Cards").get_child_count() == 4, "four formation cards")
	var card = formation.get_node("Body/Cards/Slot0")
	check(card.find_child("Parts", true, false).get_child_count() == 4, "four parts on formation")
	check(card.preview.viewport.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_OFF, "static preview does not interpolate cached transforms")
	check(card.find_child("PilotInformation", true, false) != null, "pilot information reserved")
	check(card.get_global_rect().end.y <= 720, "formation card fits")
	check(card.inventory_number.text.begins_with("#") and card.inventory_number.size.x > 20, "formation inventory number visible beside role")
	check(card.metadata.get_child_count() >= 2, "formation faction and era are tags")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw; root.get_texture().get_image().save_png("res://artifacts/formation-new.png")
	card.replace_requested.emit(); await settle()
	var dialog = formation.get_children().filter(func(n): return n is AcceptDialog)[0]
	var picker = dialog.find_child("InventoryPicker", true, false)
	check(picker.grid.get_child_count() > 0, "replacement picker has unit cards")
	if DisplayServer.get_name() != "headless": check(picker.grid.columns >= 5, "1280px rendered picker shows at least five cards per row")
	check(dialog.get_ok_button().disabled, "confirmation requires selection")
	for item in picker.cards.values():
		check(item.find_child("InventoryNumber", true, false) == null and item.find_child("Kit", true, false) == null and item.find_child("FormationStatus", true, false) != null, "compact card keeps status and omits inventory number and kit")
		check(item.content.get_combined_minimum_size().x <= item.content.size.x and item.content.get_combined_minimum_size().y <= item.content.size.y and item.get_global_rect().encloses(item.content.get_global_rect()), "inventory content fits within the actual card margins")
		check(item.find_child("MasteryProgress",true,false).size.x == 36, "mastery bar stays compact")
		var scroll = picker.grid.get_parent().get_parent()
		check(item.get_global_rect().end.x <= scroll.get_v_scroll_bar().get_global_rect().position.x, "inventory card clears the scrollbar")
		check(is_equal_approx(item.find_child("UnitPortrait", true, false).size.x, item.find_child("UnitPortrait", true, false).size.y), "unit portrait is square")
		check(item.find_child("FormationStatus", true, false).get_parent().name == "Details", "formation status follows cooldown")
		check(item.find_child("MasteryProgress",true,false).get_parent().name == "Terrain" and item.find_child("MasteryProgress",true,false).size.y >= 18 and item.find_child("MasteryLevel",true,false).size.x >= 32,"mastery bar fits next to terrain badges")
		var status = item.find_child("FormationStatus", true, false)
		check(status.position.x >= 78 and status.size.x >= 30 and status.get_global_rect().end.x <= item.get_global_rect().end.x, "formation label clears four-digit stats")
		var font = item.get_theme_default_font()
		for sample in ["1300","260s","1250","250s"]:
			check(font.get_string_size(sample,HORIZONTAL_ALIGNMENT_LEFT,-1,9).x <= item.STAT_WIDTH - 11,"badge fits "+sample)
		for part in item.find_child("Parts",true,false).get_children(): check(is_equal_approx(part.size.x,part.size.y), "part slot stays square")
	check(formation.get_node("FormationPickerBackdrop").visible, "picker shows backdrop")
	check(dialog.size.x <= 1280 and dialog.size.y <= 720, "picker fits window")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw; root.get_texture().get_image().save_png("res://artifacts/hangar-picker.png")
	picker.select(0); picker.search.text = "no_matching_unit_zz"; picker.refresh(); await settle()
	check(picker.cards.is_empty() and picker.empty_label.visible and picker.selected == -1 and picker.confirm_button.disabled, "empty filter clears selection and disables confirmation")
	picker.search.text = ""; picker.role.select(1); picker.terrain.select(2); picker.refresh(); await settle()
	for index in picker.cards:
		var filtered: Dictionary = session.model(session.hangar_units[index])
		check(filtered.unit.get("combatRole", "normal") == "raid" and float(filtered.unit.stats.adaptability.get("space",0)) >= 90, "combined role and terrain filters")
	picker.role.select(0); picker.terrain.select(0); picker.search.text = "#002"; picker.refresh(); await settle()
	check(picker.cards.size() == 1 and picker.cards.has(1), "inventory number search")
	picker.search.text = ""; picker.refresh(); await settle()
	var selected: Dictionary = session.hangar_units[1].duplicate(true)
	selected.hangar_index = 1
	var previous: Dictionary = session.formation[0].duplicate(true)
	picker.select(1); await settle()
	check(session.formation[0] == previous, "selection does not commit")
	picker.confirm_button.pressed.emit(); await settle()
	check(session.formation[0] == selected, "replace copies selected hangar config")
	check(not formation.has_node("FormationPickerBackdrop"), "confirm removes backdrop")
	session.formation[0].kit = "test_independent"
	check(session.hangar_units[1].kit == selected.kit, "formation config independent")
	session.formation[0] = selected.duplicate(true)
	card.replace_requested.emit(); await settle()
	dialog = formation.get_children().filter(func(n): return n is AcceptDialog)[0]
	picker = dialog.find_child("InventoryPicker", true, false)
	check(picker.cards[1].find_child("FormationStatus", true, false).text == "编组中", "compact card reports assignment without a slot number")
	picker.select(0); picker.find_child("Close", true, false).pressed.emit(); await settle()
	check(not formation.has_node("FormationPickerBackdrop"), "close button removes backdrop")
	check(session.formation[0] == selected, "cancel preserves formation")
	card.replace_requested.emit(); await settle()
	dialog = formation.get_children().filter(func(n): return n is AcceptDialog)[0]
	dialog.find_child("InventoryPicker", true, false).remove_button.pressed.emit(); await settle()
	check(not session.formation[0].enabled, "remove disables formation slot")
	check(card.get_node("Column/Empty").visible and not card.get_node("Column/Body").visible, "removed slot displays empty card")
	menu.queue_free(); await settle()
	print("HANGAR checks=", checks, " failures=", failures); quit(1 if failures else 0)
