extends SceneTree
var checks := 0
var failures := 0
func check(value, message):
	checks += 1
	if not value: failures += 1; push_error(message)
func _initialize(): call_deferred("run")
func settle():
	for i in range(8): await process_frame
	if DisplayServer.get_name() != "headless": await create_timer(0.2).timeout
func run():
	var session = root.get_node("Session"); var catalog = root.get_node("Catalog")
	session.save_path = "user://maintenance_revision_test.json"; session.reset_formation(); session.hangar_units = []; session.ensure_hangar(); session.room = {}; session.save_profile()
	var visual = load("res://scripts/gm_visual.gd").new()
	for id in ["MS_09", "MS_09D", "MS_09R", "MS_09R_CharCustom"]:
		for variant in catalog.definition(id).data.variants:
			var model = catalog.model(session.default_config(id, str(variant.id))); visual.model = model
			var equipped: Array = []
			for index in model.main_slots + model.secondary_slots: equipped.append(str(model.weapons[int(index)].id))
			var has_saber: bool = equipped.any(func(w): return "HeatSaber" in w)
			var holsters: Array = model.unit.layers.filter(func(l): return l.name == "ZN_HeatSaber_Holstered")
			check(holsters.size() == 1, id + " " + str(variant.id) + " one holster")
			if holsters.is_empty(): continue
			check(visual.layer_visible(holsters[0], {"heldWeapon":"ZN_380mmBazooka","weaponDisplayIndex":0}) == has_saber, id + " holster matches equipped kit")
			for w in equipped:
				if "HeatSaber" in w: check(not visual.layer_visible(holsters[0], {"heldWeapon":w,"weaponDisplayIndex":1}), id + " no duplicate sword while held")
	visual.free()
	root.size = Vector2i(1280,720)
	var menu = load("res://scenes/main_menu/menu.tscn").instantiate(); root.add_child(menu); menu.show_section("base"); menu.show_page("customize"); await settle()
	check(not menu.page_buttons.has("hangar"), "no independent hangar navigation")
	var page = menu.pages.active_nodes[0]
	check(page.sell_button.is_visible_in_tree() and page.paint_button.is_visible_in_tree() and page.roster_buttons[page.hangar_index].get_meta("selected_unit"),"initial unit actions and selection")
	check(page.get_node("Main/Tabs").get_child_count() == 4, "four maintenance tabs")
	check(page.get_node("Main/Performance").visible, "performance default")
	check(page.get_node("Roster/Scroll/CenteredRows/Rows").columns == 2, "maintenance roster shows two compact cards per row")
	check(not page.has_node("Main/Header/Back") and page.get_node("Main").size.x >= 600, "maintenance details keep original width without back button")
	var roster_scroll: ScrollContainer = page.get_node("Roster/Scroll")
	check(page.get_global_rect().end.x <= menu.get_global_rect().end.x and menu.sidebar.get_global_rect().position.x >= 0, "maintenance fits inside full menu")
	check(roster_scroll.get_node("CenteredRows/Rows").get_global_rect().end.x <= roster_scroll.get_v_scroll_bar().get_global_rect().position.x, "roster ends before the scrollbar")
	var dom := -1
	for i in range(session.hangar_units.size()):
		if session.hangar_units[i].unit == "MS_09": dom = i; break
	check(dom >= 0, "owned Dom available")
	page.roster_buttons[dom].pressed.emit(); await settle()
	check(page.config.unit == "MS_09" and page.roster_buttons[dom].get_meta("selected_unit"), "selection and highlight")
	check(page.get_node("Main/Performance/Top/Preview").find_child("ChoosePaint", false, false) == null, "preview paint selector removed")
	check(page.get_global_rect().end.x <= 1280 and page.get_global_rect().end.y <= 720, "maintenance fits screen")
	var main = page.get_node("Main")
	check(main.size.x <= (page.size.x - page.get_node("Roster").custom_minimum_size.x) * 0.75, "details at least 25 percent narrower")
	check(absf(main.get_global_rect().end.x - page.get_global_rect().end.x) <= 1, "details anchored to right edge")
	check(page.get_node("Roster").size.x > 400, "inventory expands into released width")
	check(absf(page.get_node("Main/Performance/Top/Preview").size.x - page.get_node("Main/Performance/Summary/Costs").size.x) <= 1, "cost and cooldown match preview width")
	check(absf(page.get_node("Main/Performance/Top/RadarFrame").size.x - page.get_node("Main/Performance/Summary/Mastery").size.x) <= 1, "mastery matches radar width")
	check(page.get_node("Main/Header/Role").role == page.model.unit.get("combatRole"), "selected unit has role badge")
	check(page.roster_buttons[dom].find_child("Role", true, false) != null, "inventory card has role badge")
	var attributes = page.get_node("Main/Performance/Bottom/Performance/Column/Scroll/Rows")
	var boost = attributes.get_children().filter(func(row): return row.get_meta("attribute") == "推进速度")[0]
	check(boost.get_meta("change") < 0 and boost.get_node("Value").get_theme_color("font_color") == Color("ff9292"), "reduced effective boost shown red")
	var cost_row = attributes.get_children().filter(func(row): return row.get_meta("attribute") == "费用")[0]
	check(is_zero_approx(cost_row.get_meta("change")) and not cost_row.get_node("Value").has_theme_color_override("font_color"), "kit price is not a green performance bonus")
	check(not page.get_node("Main/Performance/Bottom/Bonuses/Column/Scroll/Rows").get_children().any(func(row): return str(row.get_meta("attribute")).begins_with("套件")), "no separate kit modifier rows")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw; root.get_texture().get_image().save_png("res://artifacts/maintenance-performance.png")
	page.get_node("Roster/Search").text = "MS_09"; page.refresh_roster()
	check(page.roster_buttons.size() > 0 and page.roster_buttons.size() < session.hangar_units.size(), "search narrows inventory")
	page.get_node("Roster/Filters/Faction").select(1); page.refresh_roster(); check(page.roster_buttons.is_empty(), "faction combines with search")
	page.get_node("Roster/Search").text = ""; page.get_node("Roster/Filters/Faction").select(0); page.refresh_roster()
	for tab in range(1,4):
		page.select_tab(tab); await settle(); check(page.get_node("Main/Equipment").visible and not page.get_node("Main/Performance").visible, "equipment tab " + str(tab))
	page.select_tab(1); await settle()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw; root.get_texture().get_image().save_png("res://artifacts/maintenance-weapons.png")
	check(page.get_node("Roster/Capacity").max_value == session.inventory_capacity() and page.get_node("Roster/Capacity").value == session.hangar_units.size(), "capacity bar shows occupied slots")
	check(page.get_node("Roster/Heading/AddUnit").visible, "developer add moved to heading")
	var retained_index: int = page.hangar_index
	session.hangar_units.append(session.default_config("EMS_10")); page.hangar_index = session.hangar_units.size() - 1; page.refresh(); page.select_tab(1); await settle()
	for i in range(page.entries.size()):
		if page.entries[i].kind == "weapon" and page.entries[i].data.id == "ZN_Panzerfaust_Orange":
			page.select_equipment(i); await settle()
			check(page.get_node("Main").get_global_rect().end.x <= 1280 and page.get_node("Main/Equipment/Content/Details").size.x < 500, "shield panzerfaust details do not stretch panel")
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw; root.get_texture().get_image().save_png("res://artifacts/shield-weapon-details.png")
	page.hangar_index = retained_index; page.refresh()
	page.add_unit_dialog(); await settle()
	var add_dialog = page.get_children().filter(func(n): return n is ConfirmationDialog)[0]
	var add_picker = add_dialog.get_children().filter(func(n): return n.get_script() == load("res://scripts/ui/inventory_picker.gd"))[0]
	check(add_picker.catalog_mode and add_picker.grid.get_child_count() <= 12 and not add_picker.remove_button.visible, "developer add reuses paged catalog picker")
	add_picker.search.text = "RGM_79"; add_picker.refresh(); await settle()
	check(not add_picker.cards.is_empty(), "add catalog search works")
	var previous_count: int = session.hangar_units.size()
	add_picker.select(add_picker.cards.keys()[0]); add_picker.confirm_requested.emit(); await settle()
	check(session.hangar_units.size() == previous_count + 1 and page.hangar_index == session.hangar_units.size() - 1, "developer add confirms selected catalog unit")
	check(page.get_node("Roster/Capacity").value == session.hangar_units.size() and page.get_node("Roster/Capacity").max_value >= session.hangar_units.size(), "capacity updated after add")
	var formation_before := JSON.stringify(session.formation)
	if page.kit_ids.size() > 1: page.select_kit(1)
	check(JSON.stringify(session.formation) == formation_before, "inventory maintenance preserves formation")
	page.back_requested.emit(); await settle()
	menu.pages.active_nodes[0].get_node("Body/Cards/Slot0").customize_requested.emit(); await settle()
	check(menu.pages.active_nodes[0].hangar_index == -1 and menu.pages.active_nodes[0].config.unit == session.formation[0].unit, "formation maintenance restores requested slot")
	menu.queue_free(); await settle(); print("MAINTENANCE checks=", checks, " failures=", failures); quit(1 if failures else 0)
