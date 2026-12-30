extends SceneTree
var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	print("PASS " if ok else "FAIL ",label)
	if not ok: failures += 1

func run():
	var s = root.get_node("Session")
	s.save_path="user://test-approach.json"
	s.reset_formation()
	s.create_room()
	s.select_map("ORBITAL_FRONT_3BASE")
	var team_size := 18 if "--full" in OS.get_cmdline_user_args() else 5
	s.room.team_size=team_size
	s.room.enemies=team_size
	s.room.faction=false
	seed(379)
	var w=load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	w.suspended=false
	await physics_frame
	await physics_frame
	var homes = [w.control_points[0],w.control_points[3],w.control_points[1],w.control_points[4]]
	var headed=[0,0,0,0]
	var starters=[0,0,0,0]
	for a in w.actors:
		if a.is_player: continue
		a.position=a.initial_position
		a.set_deployment_pending(false)
		a.entry_remaining=0
		var group:int=2*a.team+a.spawn_index%2
		var p=homes[group]
		var pick=w.ai.attack_objective(a).position
		starters[group]+=1
		if pick==Vector2(p.x,p.y): headed[group]+=1
	check(headed==starters and headed.min()>0,"opening targets "+str(headed)+" / "+str(starters))
	for i in 4:
		var own=Vector2(homes[i].x,homes[i].y)
		var mid=Vector2(w.control_points[2].x,w.control_points[2].y)
		var clear:bool=w.line_clear(own,mid)
		for index in range(i%2,18,2):
			var spawn=w.spawn_position(i/2,index)
			clear=clear and w.line_clear(spawn,own) and not w.city.grid.is_point_solid(w.city.cell_for(spawn))
		check(clear,"9 clear spawns and central exit from "+str(i))
	var captured=[-1.0,-1.0,-1.0,-1.0]
	for step in 2100:
		w._physics_process(1.0/60)
		for i in 4:
			if homes[i].owner==i/2 and captured[i]<0: captured[i]=w.elapsed
		if captured.min()>0: break
	check(captured.min()>0,"AI captured four near points at "+str(captured))
	for i in 4:
		check(w.reinforcement_route(i/2,homes[i]).get("source","")==s.city.bases[i].id,"nearest live carrier for point "+str(homes[i].number))
	var mid_targets=[0,0]
	for a in w.actors:
		if not a.is_player and w.ai.attack_objective(a).position==Vector2(s.city.width,s.city.height)*0.5: mid_targets[a.team]+=1
	check(mid_targets.min()>0 and mid_targets.max()<team_size-1,"central detachment and lane push "+str(mid_targets))
	for team in 2:
		w.city.apply_building_health("hq-"+s.city.bases[2*team].id,0)
		check(w.recall_bases(team).size()==1 and w.reinforcement_route(team,homes[team*2]).get("source","")==s.city.bases[2*team+1].id,"surviving ship handles both lanes")
	print("CHECK approach ",failures," failures")
	quit(failures)
