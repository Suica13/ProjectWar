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
	check(session.city.width==9375 and session.city.height==6250,"contract world expands on top of its existing 7500 x 5000 layout")
	check(session.room.capacity==5,"offline contract capacity is five")
	check(room.mode_picker.selected_path==["mission","contract","difficulty_1"] and room.mode_picker.selectors[2].item_count==5,"contract is a cooperative submode")
	check(room.briefing_panel==null and room.get_node("Actions/Start").disabled,"contract entrance stays locked")
	session.room.entry=0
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
	check(not op.has_method("objective"),"contract AI policy is removed from mission rules")
	check(w.ai.issue_order(w.actors[9].actor_id,"map_script",{"kind":"hold","position":op.point("hold")}),"contract enemies accept generic map-script orders")
	w.player.hp=0;op.died(w.player);op.step(0.1)
	check(op.available(w.player)==1 and w.player.actor_id in op.state.rally,"loss consumes one slot and rallies squad")
	w.player.hp=w.player.attributes.hp;op.state.rally.clear()
	w.player.position=op.point("cargo")
	var interact:=InputEventKey.new()
	interact.physical_keycode=KEY_G
	interact.pressed=true
	screen._input(interact)
	screen._physics_process(0.016)
	w._apply_command(w.player,w.commands.get(w.player.actor_id,{}))
	check(op.state.carrier==w.player.actor_id and not w.player.order_flight,"G interacts without flight")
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
