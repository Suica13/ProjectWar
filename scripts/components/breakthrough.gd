extends RefCounted

const Modes = preload("res://scripts/core/battle_modes.gd")
var attacker: int
var stage := 0
var retreat_until := 0.0
var won := false
var boundaries: Array
var width: float
var cost_cache := {}
var marker: Node2D
var last_limit := -1
var last_retreat := false
var guide_retreat := false

# Author once in attack-relative coordinates. The server and each client load
# a fresh copy, including routes and collision geometry, for the selected side.
static func orient(map: Dictionary, side: int) -> void:
	for base in map.bases:
		base.owner = 1 - side
		if side == 1:
			base.x = map.width - base.x
			base.angle = 0
	for point in map.points:
		if side == 1: point.x = map.width - point.x
		point.owner = side if point.sector < 0 else 1 - side
		point.progress = 1.0
		point.locked = point.sector != 0
	for cover in map.cover:
		if side == 1: cover[0] = map.width - cover[0]
		map.obstacles.append({"id":"baffle-%d" % map.obstacles.size(), "x":cover[0], "y":cover[1],
			"width":180, "height":320, "owner":-1, "hp":1000000000, "fixed":true})

func _init(map: Dictionary, side: int) -> void:
	attacker = side
	boundaries = map.sectors
	width = map.width

func budget() -> int:
	return (stage + 1) * Modes.REINFORCEMENTS

func cost_limit() -> int:
	return Modes.COST_LIMITS[stage]

func permits(config: Dictionary) -> bool:
	if config.is_empty(): return false
	var key := str(config.unit) + "/" + str(config.get("kit",""))
	if not cost_cache.has(key): cost_cache[key] = Session.loadout_cost(config)
	return cost_cache[key] <= cost_limit()

func snapshot() -> Dictionary:
	return {"stage":stage, "until":retreat_until}

func restore(state: Dictionary) -> void:
	stage = clampi(int(state.stage), 0, Modes.COST_LIMITS.size()-1)
	retreat_until = float(state.until)

func depth(x: float) -> float:
	return x if attacker == 0 else width - x

func behind(actor) -> bool:
	return actor.team != attacker and depth(actor.position.x) < boundaries[stage]

func update_boundary(world) -> void:
	var retreat := retreat_until > 0.0
	var attack: bool = world.player.team == attacker
	var edge := stage + 1 if attack and not retreat else stage
	var guide := retreat and not attack
	if edge == last_limit and last_retreat == retreat and guide_retreat == guide: return
	last_limit = edge
	last_retreat = retreat
	guide_retreat = guide
	if marker == null:
		marker = Node2D.new()
		world.city.add_child(marker)
		marker.draw.connect(_draw_boundary)
	marker.position.x = depth(boundaries[edge])
	marker.queue_redraw()

func _draw_boundary() -> void:
	var height := float(Session.city.height)
	var shade := Color("ffc569") if last_retreat else Color("ee7965")
	marker.draw_rect(Rect2(-12,0,24,height),Color(shade,0.16))
	marker.draw_dashed_line(Vector2.ZERO,Vector2(0,height),shade,4,44)
	if guide_retreat:
		var direction := 1.0 if attacker == 0 else -1.0
		for y in range(80,int(height),155):
			for x in [0,26]:
				var middle := Vector2(direction*(x+20),y)
				var tip := middle+Vector2(direction*17,0)
				marker.draw_polyline(PackedVector2Array([middle-Vector2(0,19),tip,middle+Vector2(0,19)]),shade,5)

func limit_movement(actor) -> void:
	if actor.awaiting_deployment or actor.hp <= 0 or actor.parked_by >= 0: return
	var current := depth(actor.position.x)
	if actor.team == attacker:
		var end: float = boundaries[stage if retreat_until > 0 else stage + 1]
		if current > end: actor.position.x = depth(end)
	elif retreat_until <= 0 and current < boundaries[stage]:
		actor.position.x = depth(boundaries[stage])

# Cached on the objective tick and replicated with the two active flags.
# Net advantage drives capture. Opposition also slows a superior force.
static func capture_rate(a: int, b: int) -> float:
	var advantage := absi(a - b)
	if advantage == 0: return 0.0
	var speed := 1.0 + minf(1.0, (advantage - 1) * 0.35)
	return speed * (0.7 if mini(a,b) > 0 else 1.0)

static func under_attack(point: Dictionary) -> bool:
	if point.get("locked",true): return false
	if int(point.owner) < 0: return true
	return int(point.get("units_b" if int(point.owner)==0 else "units_a",0)) > 0

func deployable(point: Dictionary, team: int) -> bool:
	return int(point.sector) <= stage and int(point.owner) == team and not under_attack(point)

func objective(points: Array, actor, in_transit := false) -> Dictionary:
	var targets := []
	var priority := []
	for point in points:
		if int(point.sector) != stage: continue
		targets.append(point)
		if int(point.owner) != actor.team or under_attack(point): priority.append(point)
	# Keep a pair of sentries on their own lanes when everyone else reinforces.
	var guard_lane := int(actor.spawn_index) % 6 >= 4
	var pool := targets if guard_lane or priority.is_empty() else priority
	var target: Dictionary = pool[actor.spawn_index % pool.size()]
	var destination := Vector2(target.x,target.y)
	if retreat_until > 0:
		if actor.team == attacker:
			# Form a staggered line rather than stacking on two pixels.
			var rank := int(actor.spawn_index / targets.size())
			destination.x = depth(boundaries[stage] - 140.0 - (rank / 5) * 140.0)
			destination.y += ((rank + 2) % 5 - 2) * 145.0
			return {"position":destination,"hq":false}
		if not in_transit and behind(actor):
			# Cross the nearest part of the safe line first, then redistribute.
			destination.x = depth(boundaries[stage] + 175.0)
			destination.y = actor.position.y
			return {"position":destination,"hq":false}
	return {"position":destination,"point":target,"hq":false}

func tick(world) -> void:
	if world.ended: return
	if world.remaining <= 0 or world.gauge[attacker] <= 0:
		world.finish_match()
		return
	if retreat_until > 0:
		if world.elapsed < retreat_until: return
		for actor in world.actors:
			if actor.hp > 0 and not actor.awaiting_deployment and actor.parked_by < 0 and behind(actor):
				actor.die(null)
		retreat_until = 0.0
		for point in world.control_points:
			if int(point.sector) == stage: point.locked = false
		return
	for point in world.control_points:
		if int(point.sector) == stage and int(point.owner) != attacker: return
	if stage == Modes.COST_LIMITS.size()-1:
		won = true
		world.finish_match()
		return
	stage += 1
	retreat_until = world.elapsed + Modes.RETREAT_SECONDS
	world.gauge[attacker] += Modes.REINFORCEMENTS
	world.gauge[1-attacker] = budget()
	for point in world.control_points:
		point.locked = true
		point.erase("units_a")
		point.erase("units_b")
	# Transports launched just before a sector fell must not land behind
	# the new line after the retreat order.
	for id in world.reinforcements:
		var actor = world.actors[id]
		if actor.team == attacker: continue
		var point: Dictionary = objective(world.control_points,actor,true).point
		var route: Dictionary = world.reinforcement_route(actor.team,point)
		world.reinforcements[id].merge(route,true)
	world.score_changed.emit()

func caption(world) -> String:
	var text := TranslationServer.translate("阶段 %d/3") % (stage + 1)
	var attack: bool = world.player.team == attacker
	if retreat_until > 0:
		var stranded: bool = not attack and not world.player.awaiting_deployment and world.player.hp > 0 and behind(world.player)
		var status := "等待推进" if attack else ("立即撤退，超时击毁" if stranded else "整备防线")
		var arrow := " →" if attacker == 0 else " ←"
		return text + "   " + TranslationServer.translate(status) + arrow + "  %ds" % ceili(maxf(0,retreat_until-world.elapsed))
	var names := PackedStringArray()
	for p in world.control_points:
		if int(p.sector) == stage: names.append(("✓" if int(p.owner)==attacker else "")+str(p.name))
	return text + "   " + TranslationServer.translate("进攻" if attack else "防守") + "  " + "  ".join(names) + "    COST ≤ %d" % cost_limit()
