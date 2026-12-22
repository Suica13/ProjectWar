extends SceneTree
var checks := 0
var failures := 0
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)
func _initialize() -> void:
	call_deferred("run")
func settle() -> void:
	for i in range(8): await process_frame
func run() -> void:
	var session = root.get_node("Session")
	var catalog = root.get_node("Catalog")
	session.save_path = "user://unit_mastery_sale_revision.json"
	session.unit_experience.clear()
	var alternate_id := "beam_spray" if session.default_kit_id("RGM_79") == "machine_gun" else "machine_gun"
	if OS.has_feature("editor"):
		check(session.mastery_level("RGM_79") == 5 and session.part_slot_unlocked("RGM_79", 3), "editor defaults to full mastery")
		check(session.model(session.default_config("RGM_79", alternate_id)).kit == alternate_id, "editor unlocks alternate kits")
		check(session.unit_experience.is_empty(), "editor preview leaves stored XP alone")
	session.editor_full_mastery = false
	session.hangar_units.clear()
	session.hangar_emptied_by_sale = false
	session.ensure_hangar()
	var expected = catalog.entries.filter(func(item):return not item.get("wip",false)).map(func(item):return item.id)
	check(session.inventory_capacity() == 50 and session.hangar_units.map(func(item):return item.unit) == expected, "test roster includes every non-WIP unit")
	var roster = [session.default_config(),session.default_config(),session.default_config("RGM_79_G")]
	roster[2].enabled = false
	var ids = session.participation_units(roster, {}, 0)
	check(ids.size()==2 and session.participation_units(roster, {"training":true}, 0).is_empty(),"exclude disabled slots and practice")
	check(session.award_participation(ids, 0, 1) == {"RGM_79":1000}, "loss credits each copy")
	check(session.award_participation(ids, 0, -1).is_empty(), "draw has no reward")
	session.load_profile()
	check(session.mastery_level("RGM_79")==2 and JSON.parse_string(FileAccess.get_file_as_string(session.save_path)).profile_kind=="test","XP and test marker persist")
	session.unit_experience.clear()
	session.hangar_emptied_by_sale = false
	session.hangar_units = [session.default_config("RGM_79"), session.default_config("RGM_79"), session.default_config("RGM_79_G")]
	session.technology = load("res://scripts/core/technology.gd").normalize({"resources": {"credits": 1000, "materials": 0}})
	session.reset_formation()
	for slot in session.formation: slot.enabled = false
	session.formation[0] = session.hangar_units[0].duplicate(true)
	session.formation[0].hangar_index = 0
	session.formation[1] = session.hangar_units[1].duplicate(true)
	session.formation[1].hangar_index = 1
	check(session.mastery_level("RGM_79") == 1 and session.mastery_level("RGM_79_G") == 1, "unit types start at level one")
	var alternate: Dictionary = session.default_config("RGM_79", alternate_id)
	check(session.model(alternate).kit == session.default_kit_id("RGM_79"), "nondefault kit is blocked before level two")
	session.formation[0].kit = alternate_id
	check(session.submitted_formation()[0].kit == session.default_kit_id("RGM_79") and session.formation[0].kit == alternate_id, "sender projects locked kits without modifying saved formation")
	check(session.part_slot_unlocked("RGM_79", 1) and not session.part_slot_unlocked("RGM_79", 2), "first two part slots available at level one")
	check(session.set_unit_experience("RGM_79", 1000), "experience can be stored for a unit type")
	check(session.mastery_level("RGM_79") == 2 and session.model(alternate).kit == alternate_id, "level two unlocks nondefault kits for all copies")
	check(session.submitted_formation()[0].kit == alternate_id, "sender retains unlocked kit")
	check(session.mastery_level(str(session.hangar_units[0].unit)) == session.mastery_level(str(session.hangar_units[1].unit)), "copies share mastery")
	session.set_unit_experience("RGM_79", 2000)
	check(session.mastery_level("RGM_79") == 3 and session.part_slot_unlocked("RGM_79", 2) and not session.part_slot_unlocked("RGM_79", 3), "level three unlocks third part slot")
	session.set_unit_experience("RGM_79", 4000)
	check(session.mastery_level("RGM_79") == 4 and session.part_slot_unlocked("RGM_79", 3), "level four unlocks fourth part slot")
	session.set_unit_experience("RGM_79", 8000)
	check(session.mastery_level("RGM_79") == 5 and session.mastery_progress("RGM_79").fraction == 1.0, "level five threshold and capped display")
	session.load_profile()
	check(session.mastery_level("RGM_79") == 5 and session.mastery_level("RGM_79_G") == 1, "mastery persists by unit type")
	catalog.index["RGM_79"].purchasePrice = 1000
	var menu = load("res://scenes/main_menu/menu.tscn").instantiate()
	root.add_child(menu)
	menu.show_section("base")
	menu.show_page("customize")
	await settle()
	var page = menu.pages.active_nodes[0]
	page.hangar_index = 2
	page.refresh()
	check(page.paint_button.disabled and page.paint_button.icon != null,"paint shows a lock below Lv.5")
	page.hangar_index = 0
	page.refresh()
	check(not page.paint_button.disabled and page.paint_button.icon == null,"paint unlocks at Lv.5")
	check(page.get_node("Main/Header/SellUnit").visible, "owned-unit detail offers sale action")
	check(page.get_node("Main/Performance/Summary/Mastery/Column/Title").text.ends_with("Lv.5"), "maintenance displays shared mastery")
	check(page.get_node("Main/Performance/Top/Preview/AffiliationTags").get_child_count() >= 2, "faction and era tags overlay preview")
	page.get_node("Main/Header/SellUnit").pressed.emit()
	await settle()
	var dialog: ConfirmationDialog = page.get_node("SellConfirmation")
	check(dialog.dialog_text.contains("250") and session.hangar_units.size() == 3, "sale requires confirmation and quotes quarter price")
	dialog.canceled.emit()
	dialog.queue_free()
	await settle()
	check(session.hangar_units.size() == 3, "cancel keeps unit")
	page.get_node("Main/Header/SellUnit").pressed.emit()
	await settle()
	dialog = page.get_node("SellConfirmation")
	dialog.confirmed.emit()
	await settle()
	check(session.hangar_units.size() == 2 and session.technology.resources.credits == 1250, "confirmed sale removes unit and credits quarter price")
	check(menu.find_child("Resource_credits", true, false).text == "1250", "sale refreshes displayed credits")
	check(not session.formation[0].enabled and int(session.formation[1].hangar_index) == 0, "sale clears assigned slot and shifts later inventory indices")
	check(session.mastery_level("RGM_79") == 5, "sale does not reset type mastery")
	# The live ground GM now has a production price. Isolate the missing-price case.
	var original_entry: Dictionary = catalog.index["RGM_79_G"]
	catalog.index["RGM_79_G"] = original_entry.duplicate()
	catalog.index["RGM_79_G"].erase("purchasePrice")
	catalog.index["RGM_79_G"].erase("price")
	check(session.unit_purchase_price("RGM_79_G") == 0, "unpriced unit has zero sale base")
	var free_sale: Dictionary = session.sell_hangar_unit(1)
	catalog.index["RGM_79_G"] = original_entry
	check(free_sale.ok and free_sale.credits == 0 and session.technology.resources.credits == 1250, "unpriced unit sells for zero")
	var last_sale: Dictionary = session.sell_hangar_unit(0)
	session.ensure_hangar()
	check(last_sale.ok and session.hangar_units.is_empty(), "selling final unit leaves hangar empty")
	session.load_profile()
	session.ensure_hangar()
	check(session.hangar_units.is_empty() and session.mastery_level("RGM_79") == 5, "sold-out hangar and mastery survive reload")
	menu.queue_free()
	catalog.index["RGM_79"].erase("purchasePrice")
	print("UNIT MASTERY SALE checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
