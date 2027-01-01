extends RefCounted

const Modes = preload("res://scripts/core/battle_modes.gd")
const Backend = preload("res://scripts/core/battle_backend.gd")
var _front = Backend.required("WarFront")
static var _point_rules
var attacker: int:
	get: return _front.attacker
	set(value): _front.attacker = value
var stage: int:
	get: return _front.stage
	set(value): _front.stage = value
var retreat_until: float:
	get: return _front.retreat_until
	set(value): _front.retreat_until = value
var won: bool:
	get: return _front.won
	set(value): _front.won = value
var boundaries: Array
var width: float:
	get: return _front.width
	set(value): _front.width = value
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
	boundaries = map.sectors
	_front.configure(side, map.width, PackedFloat64Array(boundaries), PackedInt32Array(Modes.COST_LIMITS), Modes.REINFORCEMENTS, Modes.RETREAT_SECONDS)

func budget() -> int:
	return _front.budget()

func cost_limit() -> int:
	return _front.cost_limit()

func permits(config: Dictionary) -> bool:
	if config.is_empty(): return false
	var key := str(config.unit) + "/" + str(config.get("kit",""))
	if not cost_cache.has(key): cost_cache[key] = Session.loadout_cost(config)
	return _front.permits(cost_cache[key])

func snapshot() -> Dictionary:
	return {"stage":stage, "until":retreat_until}

func restore(state: Dictionary) -> void:
	_front.restore(int(state.stage), float(state.until))

func depth(x: float) -> float:
	return _front.depth(x)

func behind(actor) -> bool:
	return _front.behind(actor.team, actor.position.x)

func update_boundary(world) -> void:
	var retreat := retreat_until > 0.0
	var attack: bool = world.player.team == attacker
	var edge: int = _front.boundary(world.player.team)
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

enum Transition { NONE, EXPIRE, SECURED, ADVANCE, END_RETREAT }

static func under_attack(point: Dictionary) -> bool:
	if _point_rules == null: _point_rules = Backend.required("WarFront")
	return _point_rules.under_attack(point)

func deployable(point: Dictionary, team: int) -> bool:
	return _front.deployable(point, team)

func objective(points: Array, actor, in_transit := false) -> Dictionary:
	return _front.objective(points, actor.team, actor.spawn_index, actor.position, in_transit)

func tick(world) -> void:
	if world.ended: return
	var change: int = _front.next(world.simulation, world.control_points, world.gauge[attacker], world.remaining)
	if change == Transition.NONE: return
	if change == Transition.END_RETREAT:
		for actor in world.actors:
			if _front.stranded(actor.state_kernel, actor.position.x): actor.die(null)
	_front.apply(change, world.elapsed, world.gauge, world.control_points)
	if change == Transition.EXPIRE or change == Transition.SECURED:
		world.finish_match()
		return
	if change != Transition.ADVANCE: return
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
		return text + "   " + TranslationServer.translate(status) + arrow + "  %ds" % _front.remaining(world.elapsed)
	var names := PackedStringArray()
	for p in world.control_points:
		if int(p.sector) == stage: names.append(("✓" if int(p.owner)==attacker else "")+str(p.name))
	return text + "   " + TranslationServer.translate("进攻" if attack else "防守") + "  " + "  ".join(names) + "    COST ≤ %d" % cost_limit()
