extends RefCounted
static func choose(world, actor: WarCombatActor) -> Dictionary:
	var goal := Vector2(Session.city.width, Session.city.height)/2
	var nearest := INF
	var found := false
	for base in Session.city.bases:
		if int(base.owner)==actor.team or not world.city.base_alive(base): continue
		var pos := Vector2(base.x,base.y)
		var distance := actor.position.distance_squared_to(pos)
		if distance < nearest: nearest=distance;goal=pos;found=true
	var route := goal-actor.position
	var capture: Dictionary={}
	var detour := INF
	for point in world.control_points:
		if int(point.owner)==actor.team: continue
		var pos := Vector2(point.x,point.y)
		var along := (pos-actor.position).dot(route)/maxf(1,route.length_squared())
		if along < -0.1 or along > 1.1: continue
		var extra := actor.position.distance_to(pos)+pos.distance_to(goal)-route.length()
		# Some maps connect two lanes with a central point. Allow part of
		# each wave to divert there while the rest advance along their lane.
		var allowance := 700.0
		if point.has("flankDetour") and actor.spawn_index % 3 == 1:
			allowance = float(point.flankDetour)
		if extra > allowance: continue
		var score := actor.position.distance_to(pos)+extra
		if score < detour: detour=score;capture=point
	if not capture.is_empty():return {"position":Vector2(capture.x,capture.y),"hq":false,"point":capture}
	return {"position":goal,"hq":found}
