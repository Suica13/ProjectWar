extends SceneTree

var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, title: String):
	print("PASS: " if ok else "FAIL: ", title)
	if not ok: failures += 1

func run():
	var session = root.get_node("Session")
	session.save_path = "user://budget_test_profile.json"
	session.reset_formation()
	# This fixture checks the exact 1,200 sortie and 600 refund, regardless
	# of which trainer is currently first in the starter formation.
	session.formation[0] = session.default_config("RGM_79","machine_gun")
	var catalog = root.get_node("Catalog")
	var alternate := {}
	for unit in catalog.entries:
		for kit in unit.kits:
			var config: Dictionary = session.default_config(unit.id, kit.id)
			if session.model(config).kit_cost > 0:
				alternate = config
				break
		if not alternate.is_empty(): break
	check(not alternate.is_empty(), "fixture with nonzero kit surcharge")
	if not alternate.is_empty(): session.formation[3] = alternate
	session.create_room()
	session.room.team_size = 2
	session.room.enemies = 2
	session.room.faction = false
	var start: int = session.technology.resources.credits
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_process(false)
	screen.set_physics_process(false)
	var w = screen.world
	w.set_physics_process(false)
	var a = w.player
	var id: int = a.actor_id
	var money = w.economy
	var ledger: Dictionary = money.accounts[id]
	var price: int = session.loadout_cost(screen.deployment_eligibility.configs[0]) * 4
	check(price == 1200 and money.balance(id) == 5000 and money.accounts.size() == 1, "opening balance and effective COST")
	for index in [0, 4, 5]:
		var fee: int = price if index == 0 else 0
		check(screen.deployment_cards[index].cost_label.text == str(fee), "gold tag shows sortie fee for slot " + str(index))
	var kit_model: Dictionary = session.model(session.formation[3])
	var kit_fee: int = 4 * (kit_model.base_cost + kit_model.kit_cost)
	check(screen.deployment_cards[3].cost_label.text == str(kit_fee), "card includes kit surcharge")
	screen.selection_remaining = 0
	screen._deploy()
	screen.intro_remaining = 0
	w.suspended = false
	a.entry_remaining = 0
	check(money.balance(id) == 5000 - price and ledger.spent == price, "initial sortie charged once")
	var status = screen.deployment_info
	w.gauge = [1875,3400]
	w.remaining = 76
	money.tactical_points[0] = 13
	status.update_status(w)
	var panel = status.get_node("RightFrame")
	check(panel.get_node("Rows/Metric0/Key").text == "初始预算" and panel.get_node("Rows/Metric3/Key").text == "目前收入", "initial and running labels")
	check(panel.values.map(func(l):return l.text) == ["5,000","0","1,200","3,800"], "initial budget unchanged after sortie")
	check(status.get_node("LeftFrame").values.map(func(l):return l.text) == ["1,875","3,400","13","01:16"], "status reads team gauges, shared points and time")
	screen._toggle_map()
	var tactical = screen.tactical_info
	check(tactical.get_node("LeftFrame").values.map(func(l):return l.text) == ["1,875","3,400","13","01:16"],"tactical map mirrors battle status")
	check(tactical.get_node("RightFrame").values.map(func(l):return l.text) == ["5,000","0","1,200","3,800"],"tactical map mirrors budget")
	w.remaining=73
	screen._process(0.15)
	check(tactical.get_node("LeftFrame").values[3].text == "01:13","readouts refresh while open")
	screen._toggle_map()
	screen._open_emergency_page()
	screen.base_button.pressed.emit()
	w._apply_command(a, w.commands[id])
	w.commands.clear()
	screen._physics_process(0.016)
	screen._process(0.016)
	check(a.emergency_return_remaining > 0 and money.balance(id) == 3800 and "撤出战场" in screen.hud.get_node("WarningCutin").text,"base CUTIN without advance refund")
	a.emergency_return_remaining = 0.01
	a.tick(0.02)
	screen._process(0.016)
	check(screen.deployment.visible and not screen.emergency_page.visible and screen.selection_remaining == 0 and is_equal_approx(screen.ready_at[0], w.repair_deadline(a)), "withdrawal puts the active slot in repair")
	check(money.balance(id) == 4400 and not w._finish_emergency_return(a), "one half refund even after duplicate request")
	screen.deployment_cards[4].pressed.emit()
	screen._deploy()
	check(not a.awaiting_deployment and not money.at_base(id) and ledger.spent == price * 0.5 and ledger.income == w.stats_for(a).points and ledger.income == 0, "free faction spawn returns player to battlefield")
	a.entry_remaining = 0
	check(w._begin_emergency_return(a, str(w.recall_bases(0)[0].id)), "HQ recall accepted")
	a.emergency_return_remaining = 0
	check(w._finish_emergency_return(a) and money.balance(id) == 4400, "direct redeploy is free without refund")
	var victim = w.actors[2]
	victim.configure(session.default_config("MS_06F2"))
	victim.die(a)
	check(ledger.income == 600 and w.stats_for(a).points == ledger.income, "kill pays 2 times COST, separate from refund")
	victim = w.actors[3]
	victim.configure(session.default_config("MS_06F2"))
	w.record_damage(victim, a)
	w.record_damage(victim, a)
	victim.die(w.actors[1])
	check(ledger.income == 900 and w.stats_for(a).points == ledger.income and w.stats_for(a).assists == 1, "assist pays COST once")
	a.entry_remaining = 0
	check(w._begin_emergency_return(a, money.RETURN_TO_BASE), "free sortie may return")
	a.emergency_return_remaining = 0
	check(w._finish_emergency_return(a) and ledger.income == 900 and w.stats_for(a).points == ledger.income, "free sortie refunds zero")
	screen._process(0.016)
	status.update_status(w)
	check(panel.values.map(func(l):return l.text) == ["5,000","900","600","5,300"], "running payout includes refund, kill and assist before victory bonus")
	check(screen.ready_at[4] > w.elapsed and screen.ready_at[0] > w.elapsed, "both recalled slots repairing")
	w.elapsed = maxf(screen.ready_at[4],screen.ready_at[0]) + 0.01
	var saved_spent: float = ledger.spent
	ledger.spent = 5900
	screen._update_deployment()
	screen.selected_formation = 0
	screen._deploy()
	check(screen.deploying and screen.deployment_cards[0].disabled and not screen.deployment_cards[4].disabled and ledger.spent == 5900, "insufficient balance blocks UI and direct paid deployment")
	ledger.spent = saved_spent
	screen._update_deployment()
	screen.selected_formation = 0
	screen._deploy()
	check(money.balance(id) == 4100 and ledger.spent == 1800, "fresh sortie after refund is paid")
	check(money.settle(-1,w.actors)[id].total == 6600 and money.settle(1,w.actors)[id].total == 6600, "draw and loss awards")
	w.gauge = [1200,0]
	w.finish_match()
	screen._show_result(session.last_result)
	check(session.technology.resources.credits == start+9100, "win and remaining funds credited once")
	check(screen.hud.get_node("BattleResult/Panel/Column/Footer/Payout/Terms/Total/Value").text.contains("9100"), "receipt shows final payout")
	var result_ui = screen.hud.get_node("BattleResult")
	result_ui.advance(5)
	await process_frame
	var terms = result_ui.get_node("Panel/Column/Footer/Payout/Terms")
	for key in {"Opening":"5000","Score":"900","Cost":"1800","Bonus":"5000","Total":"9100"}:
		check(terms.get_node(key+"/Value").text == {"Opening":"5000","Score":"900","Cost":"1800","Bonus":"5000","Total":"9100"}[key],"payout " + key)
	check(result_ui.get_node("Panel/Column/Body/Standings").tables[0].rows.size()==2, "post-match table includes both teammates")
	session.load_profile()
	check(session.technology.resources.credits == start+9100, "new balance survives profile reload")
	for era in ["UC0087","0093T1"]:
		money.setup({"era":era}, w.actors)
		var opening := 10000 if era == "UC0087" else 15000
		check(money.balance(id)==opening and money.settle(0,w.actors)[id].total==2*opening and money.settle(1,w.actors)[id].total==opening*3/2, "future era " + era)
	check(money.deploy(id,0,325) and money.recall(id) and money.balance(id) == 15000 - 650, "half the fee returned against expenses")
	w.ended = false
	w.match_stats.clear()
	w._award_score(a, "killScore", 325 * money.KILL_MULTIPLIER, {})
	check(money.accounts[id].income == 650 and screen.score_popup.rows[0].value == "+650","odd COST gives an integer score")
	w._award_score(a, "killScore", 325 * money.KILL_MULTIPLIER, {})
	check(money.accounts[id].income == 1300,"two odd COST awards sum exactly")
	money.setup({"training": true}, w.actors)
	check(money.accounts.is_empty(), "no practice income")
	var previous: int = session.technology.resources.credits
	var xp: Dictionary = session.unit_experience.duplicate()
	session.save_path = "user://"
	check(not session.settle_match(screen.participation,0,0,5000).saved and session.technology.resources.credits == previous and session.unit_experience == xp, "save failure rolls back credits and XP")
	screen.queue_free()
	await process_frame
	print("BUDGET failures: ", failures)
	quit(1 if failures else 0)
