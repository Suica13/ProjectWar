extends SceneTree
var failures := 0
func _initialize(): call_deferred("run")
func check(value: bool, title: String):
	print("PASS: " if value else "FAIL: ", title)
	if not value: failures += 1
func settle():
	for i in range(8): await process_frame
func run():
	var session = root.get_node("Session")
	session.reset_formation(); session.create_room()
	var menu = load("res://scenes/main_menu/menu.tscn").instantiate(); root.add_child(menu)
	check(root.content_scale_size == Vector2i(1920,1080), "shared 1920x1080 reference")
	var pages = {"lobby":["lobby","room","create_battle","server_browser","room_browser"], "base":["facilities","formation","customize","dorm","warehouse"], "catalog":["catalog","weapons"]}
	for dimensions in [Vector2i(1920,1080),Vector2i(1280,720),Vector2i(1366,768),Vector2i(2560,1440),Vector2i(2340,1080),Vector2i(2400,1080),Vector2i(2796,1290),Vector2i(2048,1536),Vector2i(3440,1440),Vector2i(1080,2400)]:
		root.size = dimensions; await settle()
		for section in pages:
			menu.show_section(section)
			for id in pages[section]:
				var start := Time.get_ticks_usec()
				menu.show_page(id)
				var elapsed := (Time.get_ticks_usec()-start)/1000.0
				await settle()
				var panel = menu.page_content.get_child(0)
				var bounds: Rect2 = panel.get_global_rect()
				check(bounds.end.x <= menu.size.x+1 and bounds.end.y <= menu.size.y+1, "%s %s bounds %s / %s (switch %.2f ms)" % [dimensions,id,bounds,menu.size,elapsed])
		menu.open_settings(); await settle()
		var settings = menu.get_node("Settings")
		check(settings.get_node("Panel").get_global_rect().end.y <= menu.size.y+1, "%s settings" % dimensions)
		settings.queue_free(); await process_frame
	menu.show_section("base"); menu.show_page("formation"); await settle()
	var formation = menu.page_content.get_child(0)
	menu.show_section("catalog"); menu.show_page("catalog"); await settle()
	var browser = menu.page_content.get_child(0)
	var first = browser.get_node("Scroll/Rows").get_child(0)
	browser.query = "吉姆"; browser.refresh(); browser.query = ""; browser.refresh()
	check(browser.get_node("Scroll/Rows").get_child(0)==first,"filter reuses card instances")
	menu.show_section("base"); menu.show_page("facilities"); await settle()
	check(not formation.is_visible_in_tree() and not formation.can_process(),"inactive pages do not render or process")
	menu.show_page("formation");await settle()
	check(menu.page_content.get_child(0)==formation,"formation retains instance across navigation")
	menu.pages.custom_hangar=-1; menu.pages.custom_slot=0;menu.show_page("customize");await settle()
	var custom = menu.page_content.get_child(0)
	menu.show_page("formation");menu.show_page("customize");await settle()
	check(menu.page_content.get_child(0)==custom,"unchanged customization reuses its page")
	menu.show_page("formation");menu.pages.custom_slot=1;menu.show_page("customize");await settle()
	check(menu.page_content.get_child(0).slot==1,"customization cache follows selected slot")
	menu.queue_free();await settle()
	session.create_room(); session.room.team_size=1; session.room.enemies=1; session.room.faction=false
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate(); root.add_child(screen)
	screen.world.set_physics_process(false)
	for dimensions in [Vector2i(1920,1080),Vector2i(1280,720),Vector2i(2400,1080),Vector2i(2796,1290),Vector2i(2048,1536),Vector2i(3440,1440)]:
		root.size=dimensions; await settle()
		screen._layout()
		for path in ["Vitals", "WeaponBar", "Deployment", "MapButton"]:
			var node = screen.hud.get_node_or_null(path)
			check(node != null,"battle widget exists: " + path)
			if node == null: continue
			var bounds: Rect2=node.get_global_rect()
			check(bounds.position.x>=-1 and bounds.position.y>=-1 and bounds.end.x<=screen.size.x+1 and bounds.end.y<=screen.size.y+1,"%s battle %s bounds" % [dimensions,path])
		screen.touch_mode=true; screen._layout()
		for zone in screen.touch_zones.values():
			check(Rect2(Vector2.ZERO,screen.size).has_point(zone),"%s touch zone inside canvas" % dimensions)
		screen.touch_mode=false
	screen.queue_free();await settle()
	print("UI RESOLUTION failures: ",failures);quit(failures)
