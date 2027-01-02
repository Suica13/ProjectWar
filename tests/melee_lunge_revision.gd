extends SceneTree

const Schema = preload("res://scripts/network/snapshot_schema.gd")
var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	if not ok:
		print("FAIL ", label)
		failures += 1

func exercise(actor, unit: String, kit: String, slot_number: int, charged: bool):
	var session = root.get_node("Session")
	actor.configure(session.default_config(unit, kit))
	actor.set_deployment_pending(false)
	actor.entry_remaining = 0
	actor.slot = actor.model.main_slots[slot_number]
	var controller = actor.arsenal
	var label := unit + (" player" if actor.is_player else " AI")
	var expected := 2.125 if charged else 1.75
	var weapon: Dictionary = actor.weapon_data()
	check(weapon.get("type") == "melee" and charged == weapon.has("meleeCharge"), label + " loadout")
	if weapon.get("type") != "melee" or charged != weapon.has("meleeCharge"): return
	var count: int = weapon.combos.size()
	var stages := [count+1, count] if charged else [0]
	# Exercise both authored values and the defaults applied to a new melee weapon.
	for defaults in [false,true]:
		if defaults:
			actor.model = actor.model.duplicate(true)
			var source: Dictionary = actor.model.weapons[actor.slot]
			source.erase("boostLungeHeat")
			source.erase("boostLungeSpeedPercent")
			if not charged and count == 1: source.combos.append(source.combos[0].duplicate(true))
			controller.reset()
		var prepared: float = controller.plans[actor.slot].charge_stage.chargeReleaseTime if charged else 0.0
		for stage in stages:
			actor.boosting = true
			actor.boost_exhausted = false
			actor.boost_heat = 5
			controller._begin_melee(actor.slot, stage, prepared)
			var title := "%s defaults=%s stage=%d" % [label, defaults, stage]
			check(is_equal_approx(controller.boost_lunge_multiplier(),expected), title + " speed")
			check(actor.boost_heat == 30, title + " first strike costs 25")
			check(actor.snapshot_columns()[Schema.ACTOR_FIELDS.find("boost_heat")] == 30, title + " snapshot heat")
			controller._step_melee(1.0/60.0)
			check(actor.boost_heat == 30, title + " no repeated cost")
			if not charged and (count > 1 or defaults):
				controller._begin_melee(actor.slot,1)
				check(actor.boost_heat == 30 and controller.boost_lunge_multiplier() == 1, title + " no second surge")
			actor.boosting = false
			controller._begin_melee(actor.slot, stage, prepared)
			check(actor.boost_heat == 30 and controller.boost_lunge_multiplier() == 1, title + " no boost")
	actor.boosting = true
	actor.boost_heat = actor.motor.boost_capacity - 20
	controller._begin_melee(actor.slot,stages[0])
	check(actor.boost_exhausted and not actor.boosting and actor.boost_heat == actor.motor.boost_capacity, label + " overheat")

func run():
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled = false
	for actor in [world.player,world.actors[1]]:
		exercise(actor,"RGM_79","",0,false)
		exercise(actor,"RX_78_3","kit_2",2,true)
		exercise(actor,"MS_06FZ","machine_gun",0,true)
	world.queue_free()
	await process_frame
	print("MELEE LUNGE failures=",failures)
	quit(failures)
