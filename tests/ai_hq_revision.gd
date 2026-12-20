extends SceneTree

var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	print("PASS " if ok else "FAIL: ", label)
	if not ok: failures += 1

func run():
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	var w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	w.ai_enabled = false
	w.suspended = false
	w.elapsed = 10
	var defender = w.player
	var attacker = w.actors[1]
	var hq: Dictionary
	for building in w.city.buildings.values():
		if not building.headquarters: building.body.collision_layer = 0
		elif building.owner == defender.team: hq = building
	var center: Vector2 = hq.wall.get_center()
	for actor in [defender, attacker]:
		actor.configure(session.default_config("RGM_79"))
		actor.set_deployment_pending(false)
		actor.entry_remaining = 0
		actor.invulnerable = 0
		actor.is_player = false
		actor.position = center + Vector2(-310 if actor == defender else 310, 0)
		actor.facing = 0 if actor == defender else PI
		actor.velocity = Vector2.ZERO
		w.ai.memory[actor.actor_id] = {"target": attacker if actor == defender else defender, "rethink": 100, "fire_after": 0, "personality": 1}
	w.spatial.rebuild(w.actors)
	await physics_frame
	check(not w.line_clear(defender.position, attacker.position), "HQ still blocks navigation")
	w.ai.think(defender)
	w.ai.think(attacker)
	check(w.commands[defender.actor_id].fire, "defender fires past friendly HQ")
	check(w.commands[attacker.actor_id].fire, "attacker engages blocking enemy HQ")
	check(absf(w.commands[attacker.actor_id].target.x - hq.wall.end.x) < 1.0, "attack targets the exposed face")
	var probe := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = Vector2(30, 100)
	probe.add_child(shape)
	probe.position = center + Vector2(250, 0)
	w.add_child(probe)
	await physics_frame
	for actor in [defender, attacker]:
		var state: Dictionary = w.ai.memory[actor.actor_id]
		var plan: Dictionary = w.ai.Combat.plan(w.ai, actor, state, state.target, center, false, 1)
		check(not plan.fire and not plan.secondary, "ordinary wall blocks fire for team %d" % actor.team)
	probe.queue_free()
	await physics_frame
	var health: float = hq.hp
	var armor: float = attacker.hp + attacker.shield_hp
	for tick in 120:
		w.ai.think(defender)
		w.ai.think(attacker)
		w._physics_process(1.0 / 60)
	check(hq.hp < health, "actual rounds damage hostile HQ")
	check(attacker.hp + attacker.shield_hp < armor, "defender rounds reach attacker")
	attacker.set_deployment_pending(true)
	var a = defender
	a.configure(session.default_config("RGM_79"))
	a.set_deployment_pending(false)
	a.entry_remaining = 0
	a.is_player = false
	a.position = Vector2(3400, 3000)
	a.velocity = Vector2.ZERO
	a.facing = 0
	w.spatial.rebuild(w.actors)
	var thrust := {"move": Vector2.ZERO, "boost": true}
	w._apply_command(a, thrust)
	check(not a.order_boost, "AI cannot start directionless thrust")
	a.is_player = true
	w._apply_command(a, thrust)
	check(a.order_boost, "local player retains forward boost")
	a.is_player = false
	a.owner_peer = 2
	w._apply_command(a, thrust)
	check(a.order_boost, "remote player retains forward boost")
	a.owner_peer = 0
	a.path_refresh = 1.0
	var nav := {}
	var goal: Vector2 = a.position + Vector2(900, 0)
	a.path = PackedVector2Array([a.position + Vector2(80, 0), goal])
	w.ai.Navigation.follow(w, a, nav, goal)
	w.elapsed += 0.32
	a.position.x += 160
	check(w.ai.Navigation.follow(w, a, nav, goal).x > 0 and a.path.size() == 1, "waypoint passed between two decisions is retired")
	goal = a.position - Vector2(900, 0)
	a.path = PackedVector2Array([goal])
	w.ai.issue_order(a.actor_id, "test", {"kind":"move", "position":goal})
	w.ai.memory[a.actor_id] = {"target":null, "rethink":100, "boost":true, "boost_direction":Vector2.RIGHT, "steer_time":w.elapsed-0.2}
	w.ai.think(a)
	var turn: Dictionary = w.commands[a.actor_id]
	check(not turn.boost and turn.move.x < 0, "sharp reversal drops boost and immediately steers toward new goal")
	a.path = PackedVector2Array([a.position + Vector2(85, 0)])
	nav = {}
	w.ai.Navigation.follow(w, a, nav, a.path[0])
	check(nav.get("braking", false), "brake before passing the last waypoint")
	for model in ["RGM_79", "MS_09"]:
		a.configure(session.default_config(model))
		a.set_deployment_pending(false)
		a.entry_remaining = 0
		a.position = w.city.open_position(center - Vector2(540, 0))
		goal = w.city.open_position(center + Vector2(540, 0))
		a.facing = 0
		a.velocity = Vector2.ZERO
		a.path.clear()
		a.path_refresh = 0
		w.commands.clear()
		w.ai.memory.clear()
		w.ai.issue_order(a.actor_id, "test", {"kind":"move", "position":goal})
		var spin := 0.0
		for tick in 1080:
			var dt := 1.0 / 60.0
			w.elapsed += dt
			w.path_budget = 10
			a.path_refresh -= dt
			a.sim_time += dt
			if tick % 3 == 0:
				w.spatial.rebuild(w.actors)
				w.ai.think(a)
				if w.commands.has(a.actor_id):
					w._apply_command(a, w.commands[a.actor_id])
					w.commands.erase(a.actor_id)
			var last: float = a.facing
			a.motor.step(dt)
			if tick >= 780: spin += absf(angle_difference(last, a.facing))
		var miss: float = a.position.distance_to(goal)
		check(miss < 90 and spin < TAU * 0.2 and not a.boosting, "%s navigates around HQ and settles, miss %.1f, final turns %.3f" % [model, miss, spin / TAU])
	w.queue_free()
	await process_frame
	quit(failures)
