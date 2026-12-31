extends SceneTree

# Two real actors, identical inputs. Replace the live values in place to
# simulate snapshot correction, including externally imposed stun and burn.
var failures := 0
var checks := 0
var events := [[], []]

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures < 6: push_error(label)

func state(a) -> Array:
	return [a.hp, a.shield_hp, a.dp, a.stun_remaining, a.health.knocked_down,
		a.health.protection, a.health.dp_delay, a.burn_remaining, a.health.burn_tick,
		a.tackle_remaining, a.tackle_cooldown, a.visual.state_clip, a.abilities.snapshot_columns(),
		a.abilities.held, a.abilities.active.get("id", ""), a.abilities.form_cooldown,
		a.death_age, a.exploded, a.respawn_remaining, a.entry_remaining, a.invulnerable]

func compare(pair: Array, label: String) -> void:
	var expected := state(pair[1])
	var actual := state(pair[0])
	check(actual == expected, "%s managed %s script %s" % [label, actual, expected])
	check(events[0] == events[1], label + " event order")
	for log in events: log.clear()

func capture(_actor, event, _data, index: int) -> void:
	events[index].append(event)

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
	check(pair[0].state_kernel != null, "C# unit kernel must be loaded")
	if pair[0].state_kernel == null:
		quit(1)
		return
	var kernel = pair[0].state_kernel
	var prior: PackedFloat64Array = kernel.cooldowns(0.5, 1, 2, 3)
	kernel.wreck(0.1, 2.5, 4.25, 7)
	check(prior == PackedFloat64Array([0.5, 1.5, 2.5]), "prior result survives another transition")
	pair[1].state_kernel = null
	for i in 2:
		var a = pair[i]
		a.configure(session.default_config("RGM_79"))
		a.set_deployment_pending(false)
		a.collision_mask = 0
		a.invulnerable = 0
		a.entry_remaining = 0
		for connection in a.feedback.get_connections(): a.feedback.disconnect(connection.callable)
		a.feedback.connect(capture.bind(i))
	var intervals := [1.0/60.0, 0.1, 0.23, 0.005, 0.51, 0.063]
	for authority in [true, false]:
		world.is_authority = authority
		for i in 180:
			for a in pair:
				a.hp = a.attributes.hp
				a.shield_hp = 210.0 if i % 7 == 0 else 0.0
				a.guarding = i % 3 == 0
				a.abilities.evasion = 0.3 if i % 5 == 0 else 0.0
				a.tackle_remaining = 0.13 if i % 8 == 0 else 0.0
				if i % 19 == 0:
					a.stun_remaining = 0.025
					a.health.knocked_down = i % 38 == 0
					a.health.dp_delay = 0.025
				var weapon := {
					"damageComponents": {"shell": 35.5, "beam": 76.5, "beamAP": 42.0, "meleeShell": 87},
					"damageProfile": {"direct": {"dp": 328 + (i % 10) * 76.25}},
					"statusStun": 1.33 if i % 13 == 0 else 0.0,
					"statusBurn": 0.61 if i % 11 == 1 else 0.0, "partBreakModifier": 0.0
				}
				if i % 9 == 0: weapon.trueDamage = 34.5
				a.apply_weapon_hit(weapon, a.position + Vector2.LEFT, null, i % 7 == 0)
			compare(pair, "hit %s/%d" % [authority, i])
			for a in pair: a.health.step(intervals[i % intervals.size()])
			compare(pair, "recover %s/%d" % [authority, i])
		for a in pair:
			a.configure(session.default_config("MS_11"))
			a.order_system = true
			a.entry_remaining = 0
			a.abilities.form_cooldown = 1.05
		for i in 240:
			for a in pair:
				if i == 83: a.order_system = false
				if i == 125:
					a.abilities.active = {"type":"overdrive", "id":"EXAM", "hpDrain":0.025}
					a.abilities.remaining = 2.2
				if i == 132: a.broken_parts["head"] = true
				a.abilities.step(1.0 / 60 if i < 80 else 0.25)
			compare(pair, "system %s/%d" % [authority, i])
	world.is_authority = true
	for a in pair:
		a.configure(session.default_config("RGM_79"))
		a.entry_remaining = 0.75
		a.tackle_cooldown = 1.3
		a.tackle_remaining = 0.25
	for i in 120:
		for a in pair:
			if i == 24:
				a.hp = 0
				a.respawn_remaining = 10
			a.tick(0.05)
		compare(pair, "lifecycle %s" % i)
	world.queue_free()
	await process_frame
	await process_frame
	print("UNIT STATE PARITY ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)
