extends SceneTree
## Fixed work per sample. Run with --headless --fixed-fps 60. Compare signatures
## before comparing timings. This excludes hit simulation, feedback and rendering.
const TICKS := 6000
const TRIALS := 5

func _initialize() -> void:
	call_deferred("run")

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
	var actor = world.player
	actor.configure(session.default_config("RGM_79"))
	actor.model = actor.model.duplicate(true)
	var gun: Dictionary = actor.weapon_data(1).duplicate(true)
	gun.template = "test_burst"
	gun.ammoCapacity = 30
	gun.heat = null
	gun.combos = []
	gun.chargeSeconds = 0
	gun.lockSeconds = 0
	gun.fireMode = "burst"
	gun.burst = {"count": 3, "interval": 0.05}
	gun.tuning.interval = 0.3
	gun.tuning.magazine = 30
	gun.tuning.reload = 0.2
	var beam: Dictionary = gun.duplicate(true)
	beam.heat = {"perShot": 31.0, "recovery": 5.0, "overheatRecovery": 9.0}
	beam.chargeSeconds = 0.3
	beam.fireMode = "charge"
	actor.model.weapons = [gun, beam, gun, gun, beam, gun, gun, beam]
	actor.slot = 0
	actor.secondary_slot = 4
	actor.stun_remaining = 0
	actor.guarding = false
	for connection in actor.fired.get_connections(): actor.fired.disconnect(connection.callable)
	for connection in actor.feedback.get_connections(): actor.feedback.disconnect(connection.callable)
	for slots in [4, 8]:
		actor.model.main_slots = [0, 1] if slots == 4 else [0, 1, 2, 3]
		actor.model.secondary_slots = [4, 5] if slots == 4 else [4, 5, 6, 7]
		for mode in ["idle", "timers", "burst", "charge"]:
			measure(actor, slots, mode)
	world.queue_free()
	await process_frame
	await process_frame
	quit()

func measure(actor, slots: int, mode: String) -> void:
	var samples: Array[float] = []
	var signature := 0
	var node = actor.arsenal
	for trial in TRIALS:
		node.reset()
		actor.order_fire = mode == "burst"
		actor.order_secondary = false
		if mode == "timers":
			for i in node.simulated_slots:
				node.weapon_ready[i] = 1500.0
				if node.weapon(i).get("heat") is Dictionary: node.heats[i] = 5000.0
				else: node.reloads[i] = 1000.0
		var start := Time.get_ticks_usec()
		for tick in TICKS:
			if mode == "charge": actor.order_secondary = tick % 30 < 25
			if tick % 150 == 0: node.resupply(5.0)
			node.step(1.0 / 60)
			if tick % 97 == 0:
				signature = hash([signature, actor.ammo, node.reserves, node.weapon_ready, node.reloads,
					node.heats, node.locked, node.jobs.size(), node.charge, node.secondary_charge])
		samples.append(float(Time.get_ticks_usec() - start) / TICKS)
	samples.sort()
	print("WEAP ", slots, " ", mode, " signature=", signature, " median_us=", samples[TRIALS >> 1])
