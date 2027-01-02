extends SceneTree

var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", label)

func check_cycle(actor, hz: int, exhausted: bool) -> void:
	var capacity := float(actor.motor.boost_capacity)
	var seconds := 5.0 if exhausted else 7.5
	var label := "%s %d Hz, %.1f s" % [actor.model.unit.id, hz, seconds]
	actor.boost_heat = capacity
	actor.boost_exhausted = exhausted
	var step := 1.0 / hz
	for i in range(roundi(seconds * hz) - 1):
		actor.motor.step(step)
	check(is_equal_approx(actor.boost_heat, capacity * step / seconds), label + " one tick remaining")
	check(actor.boost_exhausted == exhausted, label + " exhaustion preserved until full")
	actor.motor.step(step)
	check(actor.boost_heat == 0 and not actor.boost_exhausted, label + " full")

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled = false
	var actor = world.player
	for id in ["RGM_79", "RX_78_3", "RGM_79SP2"]:
		actor.configure(session.default_config(id))
		actor.entry_remaining = 0
		actor.order_boost = false
		actor.order_move = Vector2.ZERO
		actor.boosting = false
		check(actor.model.unit.id == id, id + " equipped")
		for hz in [60, 120]:
			for exhausted in [false, true]:
				check_cycle(actor, hz, exhausted)
	var pilot = preload("res://scripts/core/pilot_loadout.gd").build(root.get_node("Catalog"))
	var top = preload("res://scripts/core/armor_purge.gd").tank_top(session.model(session.default_config("MTank")))
	for unit in [pilot.unit, top.unit]:
		check(is_equal_approx(unit.duel.boostRecoverSpeed * 7.5, float(unit.boostCapacity)), unit.id + " normal")
		check(is_equal_approx(unit.duel.boostOverHeatRecoverSpeed * 5.0, float(unit.boostCapacity)), unit.id + " overheated")
	world.queue_free()
	await process_frame
	await process_frame
	print("BOOST RECOVERY failures=", failures)
	quit(failures)
