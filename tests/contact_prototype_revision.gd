extends SceneTree
var checks := 0
var failures := 0
func check(value: bool, message: String):
	checks += 1
	if not value: failures += 1; push_error(message)
func _initialize(): call_deferred("run")
func settle():
	for i in range(8): await process_frame
	if DisplayServer.get_name() != "headless": await create_timer(0.15).timeout
func run():
	var session = root.get_node("Session")
	session.save_path = "user://contact_prototype_test.json"
	session.reset_formation(); session.ensure_hangar()
	session.technology = load("res://scripts/core/technology.gd").normalize({"resources":{"credits":2700,"materials":180}})
	session.save_profile()
	root.size = Vector2i(1280,720)
	var menu = load("res://scenes/main_menu/menu.tscn").instantiate(); root.add_child(menu)
	menu.show_section("contact"); menu.show_page("tasks"); await settle()
	var tasks = menu.pages.active_nodes[0]
	check(tasks.mode == "tasks" and tasks.task_detail.get_child_count() > 0,"task list and detail visible")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw; root.get_texture().get_image().save_png("res://artifacts/contact-tasks.png")
	tasks.task_filters.get_node("Filter2").pressed.emit(); await settle()
	check(tasks.task_list.get_child_count() == 0,"task status filter selects matching missions")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw; root.get_texture().get_image().save_png("res://artifacts/contact-tasks-filtered.png")
	menu.show_page("procurement"); await settle()
	var procurement = menu.pages.active_nodes[0]
	check(procurement.mode == "procurement" and procurement.grid.get_child_count() > 0,"initial technology units available for procurement")
	var card = procurement.grid.get_child(0)
	check(procurement.get_node("BuyRow/Buy").disabled and card.find_child("Purchase",true,false) == null,"purchase action is centered below the list and pending prices")
	check(card.find_child("Price",true,false) != null and card.find_child("View",true,false).text == "图鉴","procurement shows price and catalog action")
	check(procurement.find_child("Status",true,false) == null,"procurement omits unlocked-count footer")
	check(card.find_child("Parts",true,false) == null and card.find_child("FormationStatus",true,false) == null,"procurement omits part slots and formation state")
	var id: String = card.unit_id
	card.view_requested.emit(id); await settle()
	check(menu.pages.active_nodes[0].read_only_config.unit == id,"View opens selected unit")
	menu.pages.active_nodes[0].back_requested.emit(); await settle()
	check(menu.current_page == "procurement","View returns to procurement")
	procurement = menu.pages.active_nodes[0]
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw; root.get_texture().get_image().save_png("res://artifacts/contact-procurement.png")
	for i in range(1, 4):
		procurement.get_node("Categories/Category%d" % i).pressed.emit()
		await settle()
		check(procurement.grid.get_child_count() == 0, "non-unit procurement category has no placeholder goods")
	procurement.get_node("Categories/Category0").pressed.emit()
	await settle()
	check(menu.SECTIONS.contact.pages.size() == 2 and not menu.page_buttons.has("supply"),"supply page hidden from contact navigation")
	menu.show_section("base"); menu.show_page("warehouse"); await settle()
	var warehouse = menu.pages.active_nodes[0]
	check(warehouse.get_node_or_null("Categories/Category0") == null,"warehouse no longer lists units")
	check(warehouse.category == 1,"warehouse defaults to parts")
	warehouse.get_node("Categories/Category3").pressed.emit(); await settle()
	check(warehouse.grid.get_child_count() == 2,"warehouse shows funds and materials")
	check(warehouse.grid.get_child(0).find_children("*","Label",true,false)[0].text.contains("2700"),"warehouse uses real account balance")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw; root.get_texture().get_image().save_png("res://artifacts/warehouse.png")
	check(session.technology.resources.credits == 2700 and session.technology.resources.materials == 180,"prototype actions preserve economy")
	menu.queue_free(); await settle()
	print("CONTACT PROTOTYPE checks=",checks," failures=",failures); quit(1 if failures else 0)