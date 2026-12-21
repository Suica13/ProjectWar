extends SceneTree
var checks := 0
var failures := 0
func _initialize() -> void: call_deferred("run")
func check(value: bool, message: String) -> void:
	checks += 1
	print("PASS: " if value else "FAIL: ", message)
	if not value: failures += 1
func run() -> void:
	var session = root.get_node("Session")
	session.save_path = "user://formation_overlay_test.json"
	session.reset_formation()
	session.save_profile()
	session.create_room()
	session.room.faction = false
	session.room.team_size = 1
	session.room.enemies = 1
	var config: Dictionary = session.default_config("RGM_79")
	var cost: int = session.loadout_cost(config)
	for index in range(4): session.formation[index] = config.duplicate(true)
	session.room.formation_cost_limit = cost * 3
	var result: Dictionary = session.formation_eligibility(session.formation, session.room, 0)
	check(result.available.map(func(entry): return entry.index) == [0, 1, 3], "formation cap disables third slot first")
	check(result.entries.all(func(entry): return "formation" in entry.reasons), "all filled cards receive total cost reason")
	session.room.formation_cost_limit = cost * 2
	result = session.formation_eligibility(session.formation, session.room, 0)
	check(result.available.map(func(entry): return entry.index) == [0, 1], "fourth slot is next priority under tighter cap")
	session.room.formation_cost_limit = cost
	result = session.formation_eligibility(session.formation, session.room, 0)
	check(result.available.map(func(entry): return entry.index) == [0], "second slot is disabled after third and fourth")
	session.room.formation_cost_limit = cost * 3
	session.room.unit_cost_limit = cost - 1
	session.room.faction = true
	session.room.player_team = 1
	result = session.formation_eligibility(session.formation, session.room, 1)
	check(result.entries[0].reasons.has("unit") and result.entries[0].reasons.has("faction") and result.entries[0].reasons.has("formation"), "unit, faction, formation reasons stack")
	check(result.available.is_empty() and not session.formation_issues().is_empty(), "invalid formation cannot ready or start")
	session.room.unit_cost_limit = 0
	session.room.faction = false
	session.room.player_team = 0
	root.size = Vector2i(1280, 720)
	var menu: Control = load("res://scenes/main_menu/menu.tscn").instantiate()
	root.add_child(menu)
	menu.show_section("base")
	menu.show_page("formation")
	for frame in range(5): await process_frame
	var panel: Control = menu.pages.active_nodes[0]
	for index in range(4):
		var card = panel.get_node("Body/Cards/Slot%d" % index)
		var overlay: ColorRect = card.preview.get_node("InvalidOverlay")
		check(overlay.size == card.preview.size and overlay.color.a < 1.0, "warning covers only preview")
		check(overlay.visible and overlay.get_node("Reasons").text.contains("编组 COST 超出上限"), "slot %d displays red cost warning" % (index + 1))
	if "--capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://Tester/formation-red-overlay.png")
	var warned_size: Vector2 = panel.get_node("Body/Cards/Slot0").size
	session.room.formation_cost_limit = 0
	menu.pages._refresh_formation(panel)
	for frame in 4: await process_frame
	check(warned_size == panel.get_node("Body/Cards/Slot0").size,"warning never changes formation card dimensions")
	menu.show_page("facilities")
	menu.show_page("formation")
	panel = menu.pages.active_nodes[0]
	check(not panel.get_node("Body/Cards/Slot2").invalid_overlay.visible, "returning to formation clears obsolete room warnings")
	session.room.unit_cost_limit = cost - 1
	session.room.faction = true
	session.room.player_team = 1
	menu.pages._refresh_formation(panel)
	if "--capture" in OS.get_cmdline_user_args():
		for frame in 5: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://Tester/formation-conditions.png")
	var first_warning: Label = panel.get_node("Body/Cards/Slot0").reasons
	check(first_warning.text.contains("单位 COST 超出上限") and first_warning.text.contains("阵营不符合"), "card lists both unit cap and faction failures")
	session.room.unit_cost_limit = 0
	session.room.faction = false
	session.room.player_team = 0
	session.room.formation_cost_limit = cost * 3
	menu.pages._refresh_formation(panel)
	var screen: Control = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.world.set_physics_process(false)
	screen._update_deployment()
	check(screen.deployment.find_child("Slot2", true, false).disabled, "budget-disabled slot is not selectable in deployment")
	check(not screen.deployment.find_child("Slot3", true, false).disabled, "budget-compliant slot remains selectable")
	screen.selected_formation = 2
	screen.selection_remaining = 0.0
	screen._update_deployment()
	check(screen.deployment.find_child("Confirm", true, false).disabled, "deployment confirmation rejects over-budget slot")
	screen._deploy()
	check(screen.deploying, "direct deployment call cannot bypass cost rule")
	screen.queue_free()
	menu.queue_free()
	await process_frame
	print("FORMATION RULES ", checks, " checks, ", failures, " failures")
	quit(failures)
