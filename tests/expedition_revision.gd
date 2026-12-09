extends SceneTree
var failures := 0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
	print("PASS " if ok else "FAIL ",title)
	if not ok:failures+=1

func run():
	var session=root.get_node("Session")
	session.create_room()
	session.reset_formation()
	session.room.merge({"submode":"expedition","mission_seed":6731,"entry":1,"team_size":1,"enemies":0,"briefing":true},true)
	session.select_map("DENSE_FOREST")
	var room=load("res://scenes/main_menu/pages/lobby/room.tscn").instantiate()
	root.add_child(room)
	check(session.city.width==7500 and session.city.height==5000,"contract world dimensions expanded 25 percent")
	check(session.room.capacity==5,"offline contract capacity is five")
	check(room.settings.get_node("ModeSelector").selected==1 and room.settings.get_node("Submode").item_count==1,"contract is a cooperative submode")
	check(room.briefing_panel.cards.get_child_count()==1,"briefing roster")
	check(not room.team_column(1).get_parent().visible,"single team room")
	room.briefing_panel.select_entry(0)
	check(session.room.entry==0,"host entry selection")

	var briefing = room.briefing_panel
	var formation_opened := [false]
	room.formation_requested.connect(func(): formation_opened[0] = true)
	briefing.formation_button.pressed.emit()
	check(formation_opened[0], "confirmation opens formation editor")
	check(briefing.find_children("*", "OptionButton", true, false).is_empty(), "map has no entry dropdown")
	check(briefing.cards.get_child(0).find_child("PlayerAvatar", true, false).texture != null, "roster displays player portrait")
	var chat = briefing.find_child("RoomChat", true, false)
	chat.get_node("Compose/Input").text = "briefing chat test"
	chat.send()
	check(chat.get_node("History").text.contains("briefing chat test"), "briefing sends room chat")
	await process_frame
	var preview = briefing.map_view
	var entry: Dictionary = preview.spawn_choices[1]
	var position_on_map: Vector2 = preview.map_rect().position + Vector2(entry.x, entry.y) * preview.map_rect().size / Vector2(preview.map.width, preview.map.height)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT; click.pressed = true; click.position = position_on_map
	preview._gui_input(click)
	check(session.room.entry == 1, "map click selects entry")
	briefing.select_entry(0)
	var touch := InputEventScreenTouch.new()
	touch.pressed = true; touch.position = position_on_map
	preview._gui_input(touch)
	check(session.room.entry == 1, "map touch selects entry")
	session.room.is_host = false
	briefing.select_entry(0)
	check(session.room.entry == 1 and preview.selected_base == 1, "guest cannot change entry")
	session.room.is_host = true
	briefing.select_entry(0)

	room.queue_free()
	var screen=load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	await process_frame
	var tactical=screen.tactical.find_child("Map",true,false)
	tactical.artillery_spec={"range":1200,"radius":120}
	var revision:int=root.get_node("MapCache").revision
	var motion:=InputEventMouseMotion.new()
	motion.position=tactical.size*0.3;tactical._gui_input(motion)
	var first_target:Vector2=tactical.target_cursor
	motion.position=tactical.size*0.6;tactical._gui_input(motion)
	check(tactical.target_cursor!=first_target and root.get_node("MapCache").revision==revision,"mortar reticle follows motion between map snapshots")
	var deploy_map=screen.deployment.find_child("Map",true,false)
	deploy_map._gui_input(motion)
	check(deploy_map.pointer_position==motion.position,"deployment reticle follows pointer input")
	var w=screen.world
	w.render_rect=Rect2(0,0,1000,800)
	check(w.unit_render_rect().size==Vector2(1625,1375),"unit rendering distance expanded 25 percent")
	var op=w.operation
	screen.selection_remaining=0
	if screen.first_deployment:screen._deploy()
	screen.intro_remaining=0;w.suspended=false
	check(w.player.position.distance_to(op.point("entry0"))<200,"selected corner drop")
	check(w.actors.size()==13,"mission enemy roster")
	var patrol=w.actors[9]
	op.objective(patrol,w.player)
	check(op.state.waves==1 and w.actors[-1].position.x<200,"patrol calls a reserve from the edge")
	check(op.objective(w.actors[-1],null).position==w.player.position,"reserve pursues beyond sight")
	w.player.hp=0;op.died(w.player);op.step(0.1)
	check(op.available(w.player)==1 and w.player.actor_id in op.state.rally,"loss consumes one slot and rallies squad")
	w.player.hp=w.player.attributes.hp;op.state.rally.clear()
	w.player.position=op.point("cargo");op.interact(w.player)
	w.player.position=op.point("delivery");op.interact(w.player)
	check("cargo" in op.state.done,"carry and submit")
	w.player.position=op.point("hold");op.step(29)
	check(not "hold" in op.state.done,"hold requires thirty seconds")
	op.step(1)
	for actor in w.actors:
		if actor.team==1 and actor.spawn_index<3:actor.hp=0
	w.city.buildings["hq-base"].hp=0;op.step(0.1)
	check(op.state.done.size()==4 and not w.ended,"all four objectives unlock exit")
	w.player.position=op.point("exit");op.interact(w.player);op.step(4.9)
	check(not w.ended,"extraction delay")
	op.step(0.11)
	check(w.ended and session.last_result.winner==0,"successful extraction")
	screen.queue_free();await process_frame
	session.room.team_size=2
	var squad=load("res://scripts/battle_world.gd").new();root.add_child(squad)
	squad.set_physics_process(false)
	var rules=squad.operation
	var first=squad.actors[0]
	var second=squad.actors[1]
	for actor in [first,second]:
		actor.set_deployment_pending(false)
		actor.position=rules.point("exit")
	rules.state.done=["elite","base","hold","cargo"]
	rules.interact(first);rules.step(5.1)
	check(not squad.ended and first.awaiting_deployment,"first extraction waits for teammates")
	rules.interact(second);second.position+=Vector2(500,0);rules.step(2)
	check(not rules.state.timers.has(second.actor_id),"leaving the zone cancels extraction")
	second.position=rules.point("exit");rules.interact(second);rules.step(5.1)
	check(squad.ended and session.last_result.winner==0,"squad success waits for both pilots")
	squad.queue_free();await process_frame
	session.room.team_size=1
	var wiped=load("res://scripts/battle_world.gd").new();root.add_child(wiped)
	wiped.player.hp=0
	wiped.operation.state.lost[wiped.player.actor_id]=[0,1,2,3]
	wiped.operation.step(0.1)
	check(wiped.ended and session.last_result.winner==1,"exhausted formations immediately lose")
	wiped.queue_free();await process_frame
	quit(failures)
