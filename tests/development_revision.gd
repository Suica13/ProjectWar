extends SceneTree
var checks := 0
var failures := 0
func check(value, message):
	checks += 1
	if not value: failures += 1; push_error(message)
func _initialize(): call_deferred("run")
func settle():
	for i in range(6): await process_frame
	if DisplayServer.get_name() != "headless": await create_timer(0.15).timeout
func run():
	var session = root.get_node("Session"); var tech = load("res://scripts/core/technology.gd")
	tech.definition = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/technology.json"))
	session.save_path = "user://development_revision_test.json"; session.technology = tech.normalize({}); session.reset_formation(); session.ensure_hangar(); session.save_profile()
	check(session.technology.points.EFSF == 0 and session.technology.points.ZEON == 0, "factions start at zero")
	check(not session.develop_technology("efsf_gm").ok, "prerequisite enforced")
	check(not session.develop_technology("efsf_early").ok, "insufficient points rejected")
	check(not session.develop_technology("missing").ok, "unknown project rejected")
	var migrated: Dictionary = tech.normalize({"points":{"EFSF":100}, "progress":{"efsf_early":2500,"efsf_v":1000}})
	check(tech.completed(migrated,"efsf_early") and migrated.points.EFSF == 1100, "completed retained and partial refunded")
	check(tech.normalize(migrated) == migrated and not migrated.has("progress"), "migration idempotent and progress removed")
	var project: Dictionary = tech.project("efsf_early")
	project.costs = {"credits":100,"materials":20}; project.conditions = [{"type":"mission","id":"test","name":"测试任务"},{"type":"unit","id":"RGM_79_E","name":"持有机体","count":2}]
	var test: Dictionary = tech.normalize({"points":{"EFSF":2500}})
	check(not tech.can_develop(test,"efsf_early",[]), "extra requirements enforced")
	test.resources = {"credits":100,"materials":20}; test.completed_missions = ["test"]
	check(not tech.can_develop(test,"efsf_early",[{"unit":"RGM_79_E"}]), "owned unit count enforced")
	check(tech.develop(test,"efsf_early",[{"unit":"RGM_79_E"},{"unit":"RGM_79_E"}]).ok and test.resources.credits == 0 and test.resources.materials == 0 and test.points.EFSF == 0, "all costs consumed atomically")
	project.costs = {"credits":0,"materials":0}; project.conditions = []
	root.size = Vector2i(1280,720)
	var menu = load("res://scenes/main_menu/menu.tscn").instantiate(); root.add_child(menu); menu.show_section("base"); menu.show_page("development"); await settle()
	var page = menu.pages.active_nodes[0]
	check(page.project_buttons.size() == 8, "faction tree projects")
	check(page.canvas.get_parent().horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_SHOW_ALWAYS, "bottom horizontal scrollbar")
	page.open_amount("",true); await settle()
	var input = page.amount_dialog.find_child("Amount",true,false)
	input.text = "5500"; input.text_changed.emit(input.text); page.amount_dialog.confirmed.emit(); await settle()
	check(session.technology.points.EFSF == 5500 and session.technology.points.ZEON == 0, "test grant belongs only to selected faction")
	page.open_project("efsf_early"); await settle()
	check(not page.detail_dialog.find_child("Develop",true,false).disabled, "eligible development enabled")
	check(page.detail_dialog.find_child("Results",true,false).columns == 2, "results use two columns")
	check(page.detail_dialog.find_children("*","ProgressBar",true,false).all(func(bar): return bar.name == "MasteryProgress") and page.canvas.find_children("*","ProgressBar",true,false).is_empty(), "no progress bars")
	var results = page.detail_dialog.find_child("Results",true,false)
	check(results.get_children().all(func(card): return not card.show_pilot and card.find_child("Pilot",true,false) == null), "shared result cards exclude pilot")
	check(page.get_node("ResearchBackdrop").visible, "modal backdrop visible")
	for card in results.get_children():
		check(card.content.size.x <= card.size.x and card.content.size.y <= card.size.y, "research card contains content")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw; root.get_texture().get_image().save_png("res://artifacts/development-details.png")
	var before: Dictionary = session.technology.duplicate(true)
	session.save_path = "user://nonexistent_directory/test.json"
	check(not session.develop_technology("efsf_early").ok and session.technology == before, "save failure rolls back transaction")
	session.save_path = "user://development_revision_test.json"
	page.detail_dialog.find_child("Develop",true,false).pressed.emit(); await settle()
	check(tech.completed(session.technology,"efsf_early") and session.technology.points.EFSF == 3000, "one click completes and debits exact price")
	check(not session.develop_technology("efsf_early").ok and session.technology.points.EFSF == 3000, "duplicate development cannot debit again")
	check(tech.available(session.technology,"efsf_gm"), "dependency unlock")
	var state: Dictionary = session.technology.duplicate(true); session.technology = tech.normalize({}); session.load_profile(); check(session.technology == state, "technology state survives reload")
	page.detail_dialog.queue_free(); await settle(); page.refresh()
	check(not page.has_node("ResearchBackdrop"), "closing dialog removes backdrop")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw; root.get_texture().get_image().save_png("res://artifacts/development-tree.png")
	page.faction_buttons.ZEON.pressed.emit(); await settle()
	check(page.project_buttons.has("zeon_early") and page.balance.text.ends_with("0"), "faction isolates tree and balance")
	page.open_project("zeon_next"); await settle(); check(page.detail_dialog.find_child("Develop",true,false).disabled, "locked detail cannot develop")
	menu.queue_free(); await settle(); print("DEVELOPMENT checks=",checks," failures=",failures); quit(1 if failures else 0)
