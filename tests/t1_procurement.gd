extends SceneTree

var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, message: String):
	print("PASS: " if ok else "FAIL: ", message)
	if not ok: failures += 1

func settle(capture := ""):
	for i in 6: await process_frame
	if not capture.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://Tester/t1-" + capture + ".png")

func run():
	var session = root.get_node("Session")
	var catalog = root.get_node("Catalog")
	var tech = load("res://scripts/core/technology.gd")
	var doc = load("res://scripts/developer/technology_document.gd")
	var tree: Dictionary = tech.data()
	check(tree.projects.size() == 17 and doc.validate(tree).is_empty(), "T1 technology graph validates")
	var state: Dictionary = tech.normalize({"unlocked_units":["RGM_79_E"]})
	check(state.completed.size() == 2 and "RGM_79_E" in state.unlocked_units, "existing licenses preserved")
	state.resources = {"credits":500000,"materials":500000}
	state.points = {"EFSF":100000,"ZEON":100000}
	for project in tree.projects:
		if project.initial: continue
		check(tech.develop(state,project.id).ok, "develop " + project.name)
	session.save_path = "user://test_t1_procurement.json"
	session.reset_formation()
	session.ensure_hangar()
	session.hangar_capacity = session.hangar_units.size() + 5
	var counts := {"EFSF":0,"ZEON":0}
	for item in catalog.entries:
		if item.get("wip",false): continue
		var faction: String = "ZEON" if "ZEON" in item.tags else "EFSF"
		counts[faction] += 1
		if "0079T1" not in item.tags: continue
		check(item.id in state.unlocked_units and item.purchasePrice > 0 and item.purchaseMaterials > 0, "tech path and price " + item.id)
	print("SHOP counts ", counts)
	session.technology = tech.normalize({"resources":{"credits":90000,"materials":90000},"points":{"EFSF":10000}})
	check(session.unit_purchase_price("RGM_79")==1000 and catalog.index.RGM_79.purchaseMaterials==3000,"Greed single chassis quote")
	check(not session.purchase_unit("RGM_79","EFSF").ok and not session.purchase_unit("MS_05","EFSF").ok,"locked and wrong faction purchases denied")
	check(not session.purchase_unit("RX_80PR_2","EFSF").ok,"WIP Cavalry purchase denied")
	check(session.develop_technology("Tech_EFSF_0079_AntiMSPlan").ok and session.technology.resources.credits==87000 and session.technology.resources.materials==89000 and session.technology.points.EFSF==8800,"MOD costs debited")
	var before: Dictionary = session.technology.resources.duplicate()
	var count: int = session.hangar_units.size()
	session.hangar_capacity = count
	check(not session.purchase_unit("RGM_79_E","EFSF").ok,"full hangar")
	session.hangar_capacity += 5
	session.technology.resources.materials = 0
	check(not session.purchase_unit("RGM_79_E","EFSF").ok,"insufficient materials")
	session.technology.resources = before.duplicate()
	var save_path: String = session.save_path
	session.save_path = "user://"
	check(not session.purchase_unit("RGM_79_E","EFSF").ok and session.hangar_units.size()==count and session.technology.resources==before,"failed save rolls back both resources and unit")
	session.save_path = save_path
	root.size = Vector2i(1280,720)
	var menu = load("res://scenes/main_menu/menu.tscn").instantiate()
	root.add_child(menu)
	menu.show_section("base")
	menu.show_page("development")
	await settle("tech")
	var tech_page = menu.pages.active_nodes[0]
	check(tech_page.project_buttons.size()==8 and tech_page.canvas.custom_minimum_size.x>1250,"Federation paths scroll to last column")
	tech_page.open_project("Tech_EFSF_0079_PaleRiderProject")
	await settle("results")
	var grid = tech_page.detail_dialog.find_child("Results",true,false)
	check(grid.get_child_count()==4 and grid.get_child(1) is PanelContainer,"reserved results never show fallback GM")
	check(grid.get_child(1).find_children("*","TextureRect",true,false).size()>0,"reserved unit has a real portrait")
	tech_page.detail_dialog.queue_free()
	await settle()
	menu.show_section("contact")
	menu.show_page("procurement")
	await settle("shop")
	var shop = menu.pages.active_nodes[0]
	for side in ["ZEON","EFSF"]:
		shop.contact_buttons[side].pressed.emit()
		await settle()
		check(shop.grid.get_child_count()==counts[side],side+" shop contains all playable units")
	shop._select_unit("RGM_79")
	check(shop.buy.disabled and shop.purchase_hint.text.contains("吉姆开发计划"),"locked item points to research")
	shop.query.text = "RGM_79_E"
	shop.refresh()
	await settle()
	var card = shop.grid.get_child(0)
	for pressed in [true,false]:
		var click := InputEventMouseButton.new()
		click.position = card.get_global_rect().get_center()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		root.push_input(click,true)
	await settle()
	check(shop.selected_unit=="RGM_79_E" and not shop.buy.disabled,"click selects unlocked entry")
	if not shop.buy.disabled:
		shop.buy.pressed.emit()
		await settle()
		shop.get_node("ConfirmPurchase").canceled.emit()
		await settle()
		check(session.technology.resources==before and session.hangar_units.size()==count, "cancel purchase leaves account untouched")
		shop.buy.pressed.emit()
		await settle()
		shop.get_node("ConfirmPurchase").confirmed.emit()
		await settle()
		session.load_profile()
		var unit: Dictionary = catalog.index.RGM_79_E
		check(session.hangar_units.size()==count+1 and session.hangar_units.back().unit=="RGM_79_E","duplicate acquired and persisted")
		check(session.technology.resources.credits==before.credits-unit.purchasePrice and session.technology.resources.materials==before.materials-unit.purchaseMaterials,"production price debited once")
	menu.queue_free()
	await settle()
	print("T1 failures=",failures)
	quit(int(failures > 0))
