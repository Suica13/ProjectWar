extends SceneTree
var failed := 0
func _initialize() -> void: call_deferred("run")
func check(value: bool, title: String) -> void:
	print("PASS: " if value else "FAIL: ", title)
	if not value: failed += 1
func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation(); session.create_room(); session.room.team_size = 1; session.room.enemies = 1; session.room.faction = false
	session.formation = [session.default_config("RGM_79"), session.default_config("MS_06F"), session.default_config("RGM_79_G"), session.default_config("MS_09")]
	var menu = load("res://scenes/main_menu/menu.tscn").instantiate()
	check(menu.get_child_count() > 0, "authored menu nodes exist before ready")
	root.add_child(menu); menu.show_section("base"); menu.show_page("formation")
	check(menu.page_content.find_child("Slot3", true, false) != null, "four formation cards")
	var browser = menu.page_content.get_child(0).get_node("Body/UnitBrowser")
	while browser.loading: await process_frame
	check(menu.page_content.find_child("Rows", true, false).get_child_count() == 167, "all 0079T1 units listed")
	await menu.start_battle(); check(menu.battle_screen != null, "host starts without ready confirmation")

	var screen = menu.battle_screen; var world = screen.world
	world.ai_enabled = false; world.set_physics_process(false); screen.set_physics_process(false)
	check(screen.deploying and world.suspended, "deployment selection before battle")
	screen._deploy(); check(screen.deploying, "selection countdown enforced")
	screen.selection_remaining = 0; screen.selected_formation = 3; screen.selected_base = 1; screen._deploy()
	check(not screen.deploying and world.player.model.unit.id == "MS_09", "selected Dom loadout deployed")
	check(world.player.position == world.spawn_position(world.player.team, world.player.spawn_index, 1), "chosen base controls spawn")
	screen.intro_remaining = 0; world.suspended = false
	screen._toggle_map(); check(screen.tactical.visible, "tactical map opens"); screen._toggle_map()
	world.player.invulnerable = 0; world.player.take_damage(999999, world.player.position, world.actors[1])
	check(screen.deploying and world.player.hp <= 0, "death opens redeployment")
	check(screen.ready_at[3] >= world.elapsed + session.loadout_cost(session.formation[3]) / 5.0 - 0.01, "COST divided by five sortie cooldown")
	for frame in range(660): world._physics_process(1.0 / 60)
	check(world.player.hp <= 0, "player never auto respawns")
	screen.selection_remaining = 0; screen.selected_formation = 3; screen._deploy()
	check(screen.deploying, "same loadout remains on cooldown")
	screen.selected_formation = 2; screen._deploy()
	check(not screen.deploying and world.player.model.unit.id == "RGM_79_G", "another ready formation slot can sortie")
	world.finish_match(); check(screen.hud.has_node("BattleResult") and not screen.deployment.visible, "results replace deployment UI")
	screen._return_to_room(); await process_frame
	check(menu.current_page == "room" and menu.outer.visible, "results return to room")
	menu.queue_free(); await process_frame; await process_frame
	print("PORT FLOW failures: ", failed); quit(failed)