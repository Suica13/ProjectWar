extends SceneTree

const Modes = preload("res://scripts/core/battle_modes.gd")
var failures := 0
var checks := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL: ",label)

func capture(world, actor, point):
	actor.position = Vector2(point.x,point.y)
	world._step_objectives(8.1)
	world._step_objectives(8.1)
	check(point.owner == actor.team,"full capture " + point.name)

func pick(selector, index: int):
	selector.select(index)
	selector.item_selected.emit(index)

func run():
	create_timer(40).timeout.connect(func():quit(1))
	var session = root.get_node("Session")
	session.save_path = "user://breakthrough_test.json"
	session.reset_formation()
	session.create_room()
	var room = load("res://scenes/main_menu/pages/lobby/room.tscn").instantiate()
	root.add_child(room)
	var selector = room.mode_picker
	check(selector.selected_path==Modes.DEFAULT and selector.available(),"default is old large battle")
	pick(selector.selectors[1],1)
	check(selector.selected_path==["skirmish","frontline","base_assault"] and room.get_node("Actions/Start").disabled,"frontline preview only")
	pick(selector.selectors[0],1)
	pick(selector.selectors[2],4)
	check(selector.selected_path==["mission","contract","difficulty_5"] and not room.settings.get_node("Matchup").visible,"contract difficulty and preview")
	pick(selector.selectors[0],0)
	pick(room.settings.get_node("Matchup"),1)
	pick(selector.selectors[2],1)
	check(session.room.submode=="UC0079" and session.room.variant=="breakthrough" and session.room.map==Modes.ADVANCE_MAP,"matchup survives mode change")
	pick(room.settings.get_node("AttackerRow/Attacker"),1)
	check(session.city.bases[0].owner==0 and session.city.points[0].x>4000,"B offense mirrors map")
	pick(selector.selectors[2],0)
	check(session.room.map=="NEWCITY_01" and session.city.bases.size()==4,"leave test map")
	selector.project(session.room,true,false)
	check(selector.selectors[2].is_item_disabled(1),"old relay cannot start breakthrough")
	room.free()
	var old = {"modes":["large_battle"],"submodes":["UC0079"]}
	check(Modes.matches(old,Modes.DEFAULT,"UC0079") and not Modes.matches(old,["skirmish","battlefield","breakthrough"],"UC0079"),"legacy requirements")
	check(not Modes.has_matching_path({"modes":["mission"],"matchups":["order"]}),"missions cannot require matchup")
	for side in 2:
		session.create_room()
		session.room.merge({"variant":"breakthrough","attacker":side,"team_size":3,"enemies":3,"faction":false},true)
		session.select_map("NEWCITY_01")
		var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
		root.add_child(screen)
		screen.set_process(false)
		screen.set_physics_process(false)
		var world=screen.world
		world.set_physics_process(false)
		var front=world.breakthrough
		var points=world.control_points
		check(front!=null and world.gauge==[10000,10000],"fixed team-wide budget")
		check(world.deployment_choices(side).size()==2 and world.deployment_choices(side).all(func(p):return p.sector==-1 and p.locked),"only attack entries")
		check(world.deployment_choices(1-side).size()==3 and world.recall_bases(side).is_empty(),"no attacker base and only active sector on defense")
		var hq=world.city.buildings["hq-base-Z"]
		var hp=hq.hp
		var attacker=world.actors[side*3]
		var defender=world.actors[(1-side)*3]
		var late=world.actors[(1-side)*3+1]
		world.city.damage_building(hq.body,{"damageComponents":{"shell":90000}},attacker)
		check(hq.hp==hp,"HQ is not an objective")
		var casualty=world.actors[side*3+2]
		casualty.set_deployment_pending(false)
		var debit=session.loadout_cost(casualty.config)
		casualty.die(defender)
		check(world.gauge[side]==10000-debit,"real attacker death debits sortie COST once")
		check(world.ai_formations[casualty.actor_id].ready[0]==debit/5.0,"attacker repair rate")
		for bot in world.ai_formations.values():
			check(front.permits(bot.slots[0]),"opening bot loadout eligible")
		check(world.repair_delay(side,500)==100.0 and world.repair_delay(1-side,500)==150.0,"repair multiplier")
		var expensive={}
		for unit in root.get_node("Catalog").entries:
			if unit.get("wip",false) or unit.kits.is_empty(): continue
			var config=session.default_config(unit.id)
			var cost=session.loadout_cost(config)
			if cost>600 and cost<=1000:
				expensive=config
				break
		check(not expensive.is_empty(),"test has a real high tier loadout")
		var slots=session.formation.duplicate(true)
		slots[0]=expensive
		check(not world.deployment_roster(slots,side,true).entries[0].allowed,"first sector deployment locked")
		for actor in [attacker,defender,late]:
			actor.set_deployment_pending(false)
			actor.entry_remaining=0
		var contested = points[2]
		var center := Vector2(contested.x,contested.y)
		var wing = world.actors[side*3+1]
		attacker.position = center
		defender.position = center + Vector2(0,110)
		contested.progress = 0.8
		world._step_objectives(1.0)
		check(is_equal_approx(contested.progress,0.8),"equal forces freeze capture")
		check(not world.deployment_choices(1-side).has(contested),"cannot deploy into enemy presence")
		wing.set_deployment_pending(false)
		wing.entry_remaining = 0
		wing.position = center - Vector2(0,110)
		world._step_objectives(1.0)
		check(is_equal_approx(contested.progress,0.8-0.7/8),"superior force neutralizes under fire")
		screen.deployment_info.update_status(world)
		var readout=screen.deployment_info.get_node("LeftFrame")
		check(readout.values[1].text=="0 / 2","map shows active sector progress instead of defense reserve")
		var header_in_circle=screen.hud.get_node("MatchFrame")
		header_in_circle.sync_breakthrough(world,"07:59",true,false)
		var shown=header_in_circle.front
		check(shown.focus==0 and shown.pressure[0][side]==2 and shown.pressure[0][1-side]==1,"local flag shows live balance")
		defender.position = center + Vector2(0,610)
		var last_progress = contested.progress
		world._step_objectives(1.0)
		check(last_progress-contested.progress>1.0/8,"allied numbers accelerate uncontested capture")
		wing.set_deployment_pending(true)
		attacker.position = center - Vector2(0,610)
		world._step_objectives(0.1)
		check(world.deployment_choices(1-side).has(contested),"cleared flag available again")
		late.position=Vector2(points[0].x,points[0].y)
		attacker.position=Vector2(points[4].x,points[4].y)
		defender.position=Vector2(session.city.bases[0].x,2000)
		world._step_objectives(20)
		check(points[0].owner==side and points[4].owner!=side and points[4].progress==1.0,"fixed entries and future objectives")
		world.simulation.predict(world,attacker.state_kernel,1.0/60.0,{},front)
		check(front.depth(attacker.position.x)==front.boundaries[1],"cannot pre-position in next sector")
		capture(world,attacker,points[2])
		attacker.position=Vector2(points[0].x,points[0].y+600)
		capture(world,defender,points[2])
		check(front.stage==0,"defenders can retake before sector loss")
		defender.position=Vector2(points[2].x,2000)
		capture(world,attacker,points[2])
		check(world.launch_reinforcement(late,points[3],0),"transport to threatened sector starts before enemy arrives")
		world.gauge[side]=7300
		capture(world,attacker,points[3])
		check(front.stage==1 and world.gauge[side]==17300 and world.gauge[1-side]==20000,"carry remaining tickets forward")
		check(world.deployment_roster(slots,side,true).entries[0].allowed and front.cost_limit()==1000,"second tier unlocked")
		check(front.retreat_until>0 and points.all(func(p):return p.locked),"transition locks all objectives")
		screen.deployment_info.update_status(world)
		check(readout.values[1].text=="20s","briefing shows retreat time")
		var rerouted=world.reinforcements[late.actor_id]
		check(rerouted.id in [points[4].id,points[5].id],"inbound defenders diverted to the new line")
		world.reinforcements.erase(late.actor_id)
		check(front.depth(front.objective(points,late).position.x)>front.boundaries[1],"withdrawal target is in safe area")
		check_sector_hud(screen,side)
		world._think(late)
		check(world.commands.has(late.actor_id),"AI receives withdrawal movement")
		defender.position=Vector2(points[4].x,points[4].y)
		world.elapsed=front.retreat_until+0.1
		world._step_objectives(0.1)
		check(late.hp<=0 and defender.hp>0 and world.gauge[1-side]==20000,"only stranded defenders lost, no defense ticket loss")
		check(world.ai_formations[late.actor_id].ready[0]==world.elapsed+session.loadout_cost(late.config)*1.5/5.0,"actual defender repair deadline")
		check(not points[4].locked and points[2].locked,"previous sector cannot be recaptured")
		screen._update_deployment_rules()
		screen._sync_match_header()
		var header=screen.hud.get_node("MatchFrame")
		check(header.objective.contains("1000") and header.front.cost==1000,"header shows next cap")
		var orders=header.front.orders
		check(orders.order==(orders.Order.ADVANCE if side==0 else orders.Order.DEFEND),"opening order reflects local role")
		check(not orders.visible,"deployment suppresses field effects")
		defender.position=Vector2(session.city.bases[0].x,2000)
		capture(world,attacker,points[4])
		capture(world,attacker,points[5])
		check(front.cost_limit()==1500 and world.gauge[side]==27300,"third tier and tickets")
		world.elapsed=front.retreat_until+0.1
		world._step_objectives(0.1)
		capture(world,attacker,points[6])
		capture(world,attacker,points[7])
		check(world.ended and session.last_result.winner==side,"both attack orientations win by holding final sector")
		screen.free()
		await process_frame
	network_case(session)
	session.create_room()
	session.room.merge({"variant":"breakthrough","team_size":1,"enemies":1},true)
	session.select_map(Modes.ADVANCE_MAP)
	var timeout_world=load("res://scripts/battle_world.gd").new()
	root.add_child(timeout_world)
	timeout_world.remaining=0
	timeout_world._step_objectives(0.1)
	check(timeout_world.ended and session.last_result.winner==1,"match timeout goes to the defending team")
	timeout_world.free()
	print("BREAKTHROUGH ",checks," checks, ",failures," failures")
	quit(failures)

func check_sector_hud(screen,side):
	var world=screen.world
	var actor=world.player
	var previous=actor.position
	var before=world.elapsed
	var header=screen.hud.get_node("MatchFrame")
	world.breakthrough.update_boundary(world)
	check(world.breakthrough.guide_retreat==(side==1),"only defenders see field withdrawal arrows")
	actor.position.x=world.breakthrough.depth(2400)
	header.sync_breakthrough(world,"06:35",true,false)
	var bar=header.front
	var orders=bar.orders
	check(bar.attacker==side and bar.strength==17300 and bar.maximum==20000,"only attackers supply the displayed gauge")
	check(bar.targets==PackedStringArray(["B1","B2"]) and bar.owners==PackedInt32Array([1-side,1-side]),"new sector badges")
	check(orders.visible and orders.direction==(1 if side==0 else -1),"withdrawal follows mirrored map")
	check(orders.order==(orders.Order.HOLD if side==0 else orders.Order.RETREAT),"orders depend on attacker")
	check(header.occupied_height()>header.size.y,"support alert clears the moving order strip")
	world.elapsed=world.breakthrough.retreat_until-4.5
	header.sync_breakthrough(world,"06:20",true,true)
	check(orders.urgent==(side==1) and is_equal_approx(orders.remaining,4.5),"five-second alarm only for stranded defenders")
	check(bar.display_scale<=1 and orders.mouse_filter==Control.MOUSE_FILTER_IGNORE,"non-blocking mobile strip")
	actor.position.x=world.breakthrough.depth(world.breakthrough.boundaries[1]+200)
	header.sync_breakthrough(world,"06:20",true,false)
	check(not orders.urgent and orders.order==(orders.Order.HOLD if side==0 else orders.Order.REGROUP),"safe zone clears danger")
	actor.position.x=world.breakthrough.depth(world.breakthrough.boundaries[1]-100)
	header.sync_breakthrough(world,"06:20",true,false)
	check(orders.urgent==(side==1),"moving back across the boundary restores the warning")
	header.sync_breakthrough(world,"06:20",false,false)
	check(not orders.visible and header.occupied_height()==header.size.y,"no order overlay under menus")
	actor.position=previous
	world.elapsed=before

func network_case(session):
	var client=root.get_node("LobbyClient")
	var config=session.default_config("RGM_79")
	var members=[]
	for i in 2:
		members.append({"id":i+1,"team":i,"name":"P%d"%i,"formation":[config,config,config,config]})
	client.battle={"id":92,"authority":1,"members":members,"room":{"variant":"breakthrough","attacker":1,"map":Modes.ADVANCE_MAP,"duration":180},"capacity":36,"seed":123}
	var worlds=[]
	for id in [1,2]:
		client.peer_id=id
		load("res://scripts/network/online_battle.gd").configure_session()
		var world=load("res://scripts/battle_world.gd").new()
		root.add_child(world)
		world.set_physics_process(false)
		world.network.set_physics_process(false)
		world.network.phase="playing"
		worlds.append(world)
	var host=worlds[0]
	var guest=worlds[1]
	var contested=host.control_points[2]
	for a in host.actors:
		a.set_deployment_pending(false)
		a.position=Vector2(contested.x,contested.y)
	host._step_objectives(0.1)
	var update=load("res://scripts/network/battle_interest.gd").new().select(host.network.make_snapshot(),2,true)
	var wire=load("res://scripts/network/battle_codec.gd")
	guest.network.apply_snapshot(wire.unpack(wire.pack(update)))
	check(guest.control_points[2].units_a==1 and guest.control_points[2].units_b==1,"guest receives tied flag pressure")
	check(not guest.deployment_choices(0).has(guest.control_points[2]),"guest spawn list matches authority")
	host.elapsed=33.0
	host.gauge[1]=6300
	for point in host.control_points:
		if int(point.sector)==0: point.owner=1
	host.breakthrough.tick(host)
	var view=load("res://scripts/network/battle_interest.gd").new().select(host.network.make_snapshot(),2,true)
	var codec=load("res://scripts/network/battle_codec.gd")
	guest.network.apply_snapshot(codec.unpack(codec.pack(view)))
	check(guest.breakthrough.stage==1 and guest.breakthrough.retreat_until==53 and guest.gauge[1]==16300,"filtered snapshot restores retreat and remaining strength")
	check(guest.control_points[2].locked and guest.control_points[2].owner==1,"guest sees secured objectives")
	var late_header=load("res://scripts/ui/match_header.gd").new()
	root.add_child(late_header)
	late_header.sync_breakthrough(guest,"02:27",false,false)
	check(late_header.front.strength==16300 and late_header.front.attacker==1,"late guest displays B's attacking reserve")
	check(late_header.front.orders.remaining==20 and late_header.front.targets[0]=="B1","guest uses the synchronized deadline and objective")
	late_header.free()
	host.gauge[1]=0
	host.breakthrough.tick(host)
	check(host.ended and session.last_result.winner==0,"exhaustion wins for defender")
	host.free()
	guest.free()
	client.battle={}
