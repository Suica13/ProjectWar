extends RefCounted
static func choose(world, actor: WarCombatActor) -> Dictionary:
	var goal := Vector2(Session.city.width, Session.city.height)/2
	var origin := actor.position
	var nearest := INF
	var found := false
	for base in Session.city.bases:
		if int(base.owner)==actor.team or not world.city.base_alive(base): continue
		var pos := Vector2(base.x,base.y)
		var distance := origin.distance_squared_to(pos)
		if distance < nearest: nearest=distance;goal=pos;found=true
	var route := goal-origin
	var route_len := route.length()
	var norm := maxf(1,route.length_squared())
	var capture: Dictionary={}
	var detour := INF
	for point in world.control_points:
		if int(point.owner)==actor.team: continue
		var pos := Vector2(point.x,point.y)
		var along := (pos-origin).dot(route)/norm
		if along < -0.1 or along > 1.1: continue
		var reach := origin.distance_to(pos)
		var extra := reach+pos.distance_to(goal)-route_len
		# Some maps connect two lanes with a central point. Allow part of
		# each wave to divert there while the rest advance along their lane.
		var allowance := 700.0
		if point.has("flankDetour") and actor.spawn_index % 3 == 1:
			allowance = float(point.flankDetour)
		if extra > allowance: continue
		var score := reach+extra
		if score < detour: detour=score;capture=point
	if not capture.is_empty():return {"position":Vector2(capture.x,capture.y),"hq":false,"point":capture}
	return {"position":goal,"hq":found}
