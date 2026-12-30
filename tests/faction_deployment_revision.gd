extends SceneTree

var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, title: String):
	print("PASS: " if ok else "FAIL: ", title)
	if not ok: failures += 1

func run():
	var session = root.get_node("Session")
	session.save_path = "user://test_faction_deployment.json"
	session.reset_formation()
	for team in 2:
		session.create_room()
		session.room.team_size = 2
		session.room.enemies = 2
		session.room.player_team = team
		session.room.submode = "UC0079"
		session.room.faction = true
		var expected := "RGM_79_E" if team == 0 else "MS_06F"
		var kit := "kit_0" if team == 0 else "machine_gun"
		var gun := "EF_90mmMG_Burst3" if team == 0 else "ZN_120mmMG_Burst3"
		var trainer := "RGM_79T" if team == 0 else "MS_06T"
		var original: Array = session.formation.duplicate(true)
		var rules: Dictionary = session.room.duplicate()
		rules.formation_cost_limit = 400
		var personal = session.formation_eligibility(original, rules, team)
		var roster = session.deployment_roster(original, rules, team)
		check(roster.total == personal.total and roster.entries.slice(0,4) == personal.entries, "loan slots do not consume the personal budget")
		for i in [4,5]:
			check(roster.entries[i].allowed and roster.configs[i].unit == expected and roster.configs[i].kit == kit, "team %d loan %d" % [team,i])
		for i in [6,7]:
			check(roster.entries[i].allowed and roster.entries[i].index == i and roster.configs[i] == session.default_config(trainer), "team %d trainer %d" % [team,i])
		rules.unit_cost_limit = session.model(roster.configs[4]).cost - 1
		roster = session.deployment_roster(original, rules, team)
		check(not roster.entries[4].allowed and not roster.entries[5].allowed, "room unit cap applies to both loans")
		var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
		root.add_child(screen)
		screen.set_process(false)
		screen.set_physics_process(false)
		var world = screen.world
		world.set_physics_process(false)
		var cards = screen.deployment_cards
		var right = screen.deployment.get_node("Column/Workspace/Right")
		check(cards.size() == 8 and screen.ready_at.size() == 8 and not right.pager.visible, "all four faction slots fit on one page")
		for i in [6, 7]:
			check(cards[i] == right.grid.get_child(i - 4) and cards[i].visible and not cards[i].disabled, "trainer can be selected")
		screen.selection_remaining = 0
		cards[4].pressed.emit()
		screen._deploy()
		check(screen.deployed_slot == 4 and world.player.config.unit == expected and world.player.model.kit == kit, "deploy actual faction loadout")
		check(world.player.weapon_data(world.player.slot).id == gun, "starts with the faction machine gun")
		screen.intro_remaining = 0
		world.suspended = false
		world.player.invulnerable = 0
		world.player.entry_remaining = 0
		world.player.die(null)
		screen.selection_remaining = 0
		screen._update_deployment()
		check(screen.deploying and screen.ready_at[4] > world.elapsed and cards[4].disabled and not cards[5].disabled and screen.ready_at[5] == 0, "only the destroyed slot is cooling down")
		screen.selected_formation = 4
		screen._deploy()
		check(screen.deploying, "cannot deploy the destroyed slot early")
		cards[5].pressed.emit()
		screen._deploy()
		check(not screen.deploying and screen.deployed_slot == 5 and world.player.hp > 0 and world.player.config.unit == expected, "second loan is deployable")
		for i in [6, 7]:
			world.player.invulnerable = 0
			world.player.entry_remaining = 0
			world.player.die(null)
			screen.selection_remaining = 0
			screen._update_deployment()
			check(screen.ready_at[i - 1] > world.elapsed and not cards[i].disabled, "trainer has an independent cooldown")
			cards[i].pressed.emit()
			screen._deploy()
			check(not screen.deploying and screen.deployed_slot == i and world.player.hp > 0 and world.player.config.unit == trainer, "deploy trainer %s in slot %d" % [trainer,i])
		check(session.formation == original, "personal loadouts unchanged")
		screen.queue_free()
		await process_frame
	for rules in [{"training": true}, {"submode": "expedition"}]:
		check(session.deployment_roster(session.formation, rules, 0).entries.size() == 4, "special mode preserves personal slots")
	# Simulate expansion without changing production roster or cooldowns.
	var view = load("res://scenes/battle/pages/deployment.tscn").instantiate()
	root.add_child(view)
	var panel = view.get_node("Column/Workspace/Right")
	panel.setup(5, 0)
	for frame in 4: await process_frame
	var pager = panel.pager
	var chat = view.get_node("Column/Workspace/Left/ChatPanel")
	var faction = panel.get_node("Faction")
	check(chat.global_position.y == faction.global_position.y and chat.size.y == faction.size.y, "chat aligns with faction panel with visible pager")
	check(pager.visible and pager.get_node("Previous").disabled and not pager.get_node("Next").disabled, "pager appears only for overflow")
	check(panel.grid.get_child(3).visible and not panel.grid.get_child(4).visible, "first page holds four units")
	pager.get_node("Next").pressed.emit()
	for frame in 4: await process_frame
	check(not panel.grid.get_child(0).visible and panel.grid.get_child(4).visible and panel.grid.get_child(5).disabled, "partial page pads missing cells")
	check(view.get_global_rect().end.y <= root.get_visible_rect().size.y and pager.get_node("Next").disabled, "last page fits with navigation")
	pager.get_node("Previous").pressed.emit()
	check(panel.grid.get_child(0).visible and not panel.grid.get_child(4).visible, "return to first page")
	view.queue_free()
	await process_frame
	print("FACTION DEPLOYMENT failures: ", failures)
	quit(1 if failures else 0)
