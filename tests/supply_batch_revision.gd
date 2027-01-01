extends SceneTree

var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("TRAINING")
	session.room.team_size = 1
	session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled = false
	var a = world.actors[0]
	var b = world.actors[1]
	var grid = world.spatial.native_grid
	for unit in [a, b]:
		unit.configure(session.default_config("RGM_79"))
		unit.set_deployment_pending(false)
		unit.position = Vector2(300, 400)
		unit.hp = unit.attributes.hp * 0.5
	var area := {"center":b.position, "range_squared":10000.0}
	var zones := {}
	zones[b.team] = [area, area]
	var idle := {}
	idle[b.actor_id] = 1.75
	grid.step_supply([b], zones, idle, world.ai, world, 0.5)
	check(not idle.has(a.actor_id) and idle[b.actor_id] == 2.25, "subset preserves unvisited seats")
	check(b.supplying and is_equal_approx(b.hp, b.attributes.hp * 0.5125), "only active slice heals once across overlaps")
	check(b.arsenal.supply_elapsed == 0.25, "reserve timer uses identical slice")
	idle[b.actor_id] = 0.0
	grid.step_supply([b,a], zones, idle, world.ai, world, 0.5)
	check(not b.supplying and idle[b.actor_id] == 0.5 and idle[a.actor_id] == 0, "reordered seats honor external timer edits and teams")
	b.position.x += 100
	grid.step_supply([b], zones, idle, world.ai, world, 4.0)
	check(not b.supplying and idle[b.actor_id] == 0 and b.arsenal.supply_elapsed == 0, "exact radius excluded")
	b.position = area.center
	b.arsenal.jobs = [{"slot":0}]
	grid.step_supply([b], zones, idle, world.ai, world, 4.0)
	check(not b.supplying and idle[b.actor_id] == 0, "new job list blocks supply")
	b.arsenal.jobs.clear()
	grid.step_supply([b], zones, idle, world.ai, world, 2.0)
	check(b.supplying and b.arsenal.supply_elapsed == 0, "exact threshold only enables HUD")
	grid.step_supply([b], {}, idle, world.ai, world, 1.0)
	check(not b.supplying and idle[b.actor_id] == 0, "last supply source destroyed")
	world.free()
	print("supply_batch_revision failures=", failures)
	quit(1 if failures else 0)
