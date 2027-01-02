extends SceneTree
# Compare uninterrupted simulation with repeated replacement of replicated
# columns. The 1.5x cooling rate adds three shots to the original 566-shot trace.
var checks := 0
var failures := 0
var pulses := [[], []]
var fired_counts := [0, 0]

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures < 5: push_error(reason)

func feedback(_actor, event, data, side: int) -> void:
	pulses[side].append([event, data.get("slot", -1)])

func shot(_actor, _origin, _direction, payload, side: int) -> void:
	pulses[side].append(["shot", payload.get("runtime_slot", -1), payload.get("fixed_barrel", -1),
		payload.get("charged", false), payload.get("attack_id", -1)])
	fired_counts[side] += 1

func state(a) -> Array:
	var w = a.arsenal
	var queue := []
	for job in w.jobs:
		queue.append([job.slot, job.remaining, job.get("station", -1),
			job.get("round_index", -1), job.get("charge_elapsed", 0)])
	return [a.slot, a.secondary_slot, a.ammo, w.snapshot_columns(), queue, w.empty_notified,
		w.barrels, w.secondary_held, w.primary_held, w.combo_buffered, w.wrist_active,
		w.reload_candidates, w.supply_remainders, w.supply_elapsed, w.battery_clock,
		a.cooldown, a.reload_remaining, a.heat, a.overheated, a.burst_left]

func compare(pair: Array, step: int) -> void:
	var left := state(pair[0])
	var right := state(pair[1])
	if left != right and failures == 0: print("live ", left, "\nrebound ", right)
	check(left == right, "weapon state mismatch at step %d" % step)
	check(pulses[0] == pulses[1], "weapon event order mismatch at step %d" % step)
	for log in pulses: log.clear()

func replace_columns(a) -> void:
	var w = a.arsenal
	a.ammo = a.ammo.duplicate()
	w.reserves = w.reserves.duplicate()
	w.heats = w.heats.duplicate()
	w.reloads = w.reloads.duplicate()
	w.locked = w.locked.duplicate()
	w.weapon_ready = w.weapon_ready.duplicate()
	w.empty_notified = w.empty_notified.duplicate()

func correct(a) -> void:
	# Replace some references, mutate the rest in place, like a handover.
	var w = a.arsenal
	w.weapon_ready = w.weapon_ready.duplicate()
	w.heats = w.heats.duplicate()
	w.reloads = w.reloads.duplicate()
	a.ammo = a.ammo.duplicate()
	w.reserves = w.reserves.duplicate()
	w.locked = w.locked.duplicate()
	w.heats[4] = 99.0
	w.locked[4] = true
	w.weapon_ready[0] = 0.025
	a.ammo[2] = 1
	w.reserves[2] = 5
	w.reloads[2] = 0.03

func setup(a, config: Dictionary) -> void:
	a.configure(config)
	a.model = a.model.duplicate(true)
	var gun: Dictionary = a.weapon_data(1).duplicate(true)
	gun.merge({"template":"control_test", "ammoCapacity":5, "reserveAmmo":15, "heat":null,
		"fireMode":"auto", "chargeSeconds":0, "lockSeconds":0, "combos":[], "burst":{"count":1}}, true)
	gun.tuning.merge({"interval":0.075, "windup":0, "reload":0.27, "switchTime":0.105}, true)
	var volley := gun.duplicate(true)
	volley.burst = {"count":3, "interval":0.06, "schedule":[{"time":0.0},{"time":0.15},{"time":0.15}]}
	volley.tuning.windup = 0.035
	var beam := gun.duplicate(true)
	beam.heat = {"perShot":51.0, "recovery":8.0, "overheatRecovery":65.0}
	beam.fireMode = "charge"
	beam.chargeSeconds = 0.3
	var hybrid := beam.duplicate(true)
	hybrid.energyMode = "hybrid"
	var wrist := volley.duplicate(true)
	wrist.symmetricWrist = true
	var melee: Dictionary = a.weapon_data(0)
	a.model.weapons = [gun, melee, volley, hybrid, beam, wrist, gun, volley]
	a.model.main_slots = [0, 1, 2, 3]
	a.model.secondary_slots = [4, 5, 6]
	a.weapon_ids = [gun.id, melee.id, gun.id, gun.id, gun.id, gun.id, gun.id, gun.id]
	a.slot = 0
	a.secondary_slot = 4
	a.arsenal.reset()
	a.set_deployment_pending(false)
	a.stun_remaining = 0
	a.guarding = false

func check_strikes(pair: Array, session) -> void:
	var checked := 0
	var charges := 0
	for unit in ["RGM_79", "RGM_79_Commander", "RX_78NT_1", "RX_78_3", "MS_06FZ"]:
		for a in pair:
			a.configure(session.default_config(unit))
			a.set_deployment_pending(false)
			a.entry_remaining = 0
			a.stun_remaining = 0
			a.collision_layer = 0
			a.collision_mask = 0
			a.order_move = Vector2.RIGHT
			a.order_aim = Vector2.DOWN
			a.order_boost = false
			a.order_guard = false
			a.terrain_kind = "ground"
			a.in_space = false
			a.submerged = false
		for log in pulses: log.clear()
		var arsenal = pair[0].arsenal
		for index in arsenal.plans.size():
			var source = arsenal.weapon(index)
			var size: int = source.get("combos", []).size()
			if size == 0: continue
			var extra := 0 if arsenal.plans[index].charge_stage.is_empty() else 2
			charges += extra
			for stage in size + extra:
				for a in pair:
					a.slot = index
					a.arsenal._begin_melee(index, stage)
					a.arsenal.melee_payload.boost_lunge = true
				var data: Dictionary = arsenal.current_stage()
				var hit_start := float(data.get("hitStart", 0.24))
				var hit_end := float(data.get("hitEnd", 0.44))
				var length := float(data.get("animationDuration", 1.2))
				for age in [0.0, float(data.get("chargeReleaseTime", 0.0)), hit_start, hit_end, hit_end + 0.08, length]:
					for a in pair:
						a.position = Vector2(4000, 3000)
						a.velocity = Vector2.ZERO
						a.facing = -1.25
						a.arsenal.combo_age = age
						a.motor.step(1.0 / 60)
						var before: int = fired_counts[0] if a == pair[0] else fired_counts[1]
						a.arsenal._step_melee(0.0)
						var after: int = fired_counts[0] if a == pair[0] else fired_counts[1]
						check(after - before == int(age >= hit_start and age <= hit_end), "melee contact interval")
						check(a.arsenal.melee_active() == (age < length), "melee recovery boundary")
					check(pair[0].position == pair[1].position and pair[0].velocity == pair[1].velocity,
						"%s strike motion %d at %s" % [unit, stage, age])
					compare(pair, checked)
					checked += 1
					if not arsenal.melee_active(): break
	check(checked >= 40 and charges >= 4, "regular, partial and fully charged strikes")

func check_seekers(session) -> void:
	# Compare against an exhaustive occlusion query, including lock reset
	# when the best target changes between consecutive frames.
	session.create_room()
	session.room.team_size = 18
	session.room.enemies = 18
	var world = load("res://tests/fixtures/rts_ray_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	var shooter = world.actors[1]
	shooter.configure(session.default_config("MS_06K"))
	var slot: int = shooter.weapon_ids.find("ZN_MS_06K_BigGun")
	check(slot >= 0 and shooter.arsenal.lock_seconds[slot] > 0, "guided weapon fixture")
	if slot < 0:
		world.queue_free()
		return
	shooter.slot = slot
	shooter.order_zoom = 0.5
	var expected = null
	var expected_progress := 0.0
	var duration := float(shooter.arsenal.lock_seconds[slot])
	var radius: float = shooter.arsenal.Launcher.GUIDED_AIM_RADIUS / shooter.order_zoom
	var reach: float = shooter.weapon_data(slot).tuning.get("range", 1500) * shooter.arsenal.Launcher.GUIDED_LOCK_SCALE
	var center := Vector2(4000, 3000)
	for i in world.actors.size():
		var unit = world.actors[i]
		unit.set_deployment_pending(false)
		unit.hp = 10000
		unit.position = center + Vector2.from_angle(i * 2.41) * sqrt(i) * 46
		if i % 3 != 0: world.blocked[unit.position] = true
	world.spatial.rebuild(world.actors)
	var rng := RandomNumberGenerator.new()
	rng.seed = 6192
	var probes := [0, 0]
	for i in 500:
		shooter.order_target = center + Vector2(rng.randi_range(-350,350), rng.randi_range(-350,350))
		var nearest = null
		var best := INF
		world.probes = 0
		for unit in world.actors:
			if unit.team == shooter.team or unit.awaiting_deployment or unit.exploded or unit.hp <= 0: continue
			var distance: float = shooter.order_target.distance_squared_to(unit.position)
			if distance > radius * radius or shooter.position.distance_to(unit.position) > reach: continue
			if world.line_clear(shooter.position, unit.position) and distance < best:
				best = distance
				nearest = unit
		probes[0] += world.probes
		if nearest != expected: expected_progress = 0.0
		expected = nearest
		if expected != null: expected_progress = minf(1.0, expected_progress + 0.01 / duration)
		world.probes = 0
		shooter.arsenal._update_lock(slot, 0.01)
		probes[1] += world.probes
		check(expected == shooter.arsenal.lock_targets[slot] and
			expected_progress == shooter.arsenal.lock_progress[slot], "occluded seeker target %d" % i)
	check(probes[1] < probes[0], "fewer probes on blocked targets %s" % [probes])
	print("SEEKER PROBES ", probes)
	world.queue_free()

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
	var pair := [world.player, world.actors[1]]
	check(pair[0].arsenal.native_kernel != null, "C# weapon controller loaded")
	check(pair[1].arsenal.native_kernel != null, "second actor uses the same managed controller type")
	for k in 2:
		var a = pair[k]
		for c in a.fired.get_connections(): a.fired.disconnect(c.callable)
		for c in a.feedback.get_connections(): a.feedback.disconnect(c.callable)
		a.fired.connect(shot.bind(k))
		a.feedback.connect(feedback.bind(k))
		setup(a, session.default_config("RGM_79"))
	var intervals := [1.0 / 60.0, 0.025, 0.033, 0.006, 0.095, 0.05, 0.016, 0.12]
	for i in 2400:
		for a in pair:
			var w = a.arsenal
			var delta: float = intervals[i % intervals.size()]
			if i % 410 == 409: w.reset()
			if i % 177 == 67: correct(a)
			if i % 187 == 54: w.switch_to((i / 187 + 1) % 4)
			if i % 143 == 66: w.cycle_secondary()
			if i % 317 == 76: w.trigger(7)
			if i % 55 == 29: w.reload_weapon()
			if i % 227 == 153: w.collect_ammo_pack()
			if i % 209 == 82: w.resupply(4.2)
			if i % 37 == 3: w.resupply(delta)
			a.guarding = i % 47 > 43
			a.stun_remaining = 0.3 if i % 113 == 97 else 0
			a.order_fire = i % 41 < 36
			a.order_secondary = i % 29 < 17
			if a == pair[1]: replace_columns(a)
			w.step(delta)
		compare(pair, i)
	check(fired_counts[0] == fired_counts[1] and fired_counts[0] > 100, "substantial shot sample")
	check_strikes(pair, session)
	check(fired_counts == [569,569], "combined ranged and melee count at current cooling rates")
	world.queue_free()
	await process_frame
	await process_frame
	check_seekers(session)
	await process_frame
	await process_frame
	print("WEAPON PARITY ", checks, " checks, ", fired_counts, " shots, ", failures, " failures")
	quit(1 if failures else 0)
