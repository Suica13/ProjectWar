extends "res://tests/managed_weapons_revision.gd"
# Compare both routes of the same managed kernel. Exercise the optimized
# single-hand route independently of the existing managed/script parity test.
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
	for k in 2:
		var a = pair[k]
		check(a.arsenal.native_kernel != null, "managed weapons required")
		a.arsenal.compact_dispatch = k == 0
		for c in a.fired.get_connections(): a.fired.disconnect(c.callable)
		for c in a.feedback.get_connections(): a.feedback.disconnect(c.callable)
		a.fired.connect(shot.bind(k))
		a.feedback.connect(feedback.bind(k))
		setup(a, session.default_config("RGM_79"))
		a.arsenal.select_secondary(6)
	for tick in 1200:
		for a in pair:
			var w = a.arsenal
			var phase := tick % 240
			if phase == 0:
				w.resupply(8)
				w.switch_to(0)
			if phase == 40:
				# Force a second timer without replacing the array reference.
				w.weapon_ready[2] = 0.275
				w.weapon_ready[7] = 0.201
			if phase == 73:
				# A corrected *inactive* ordinary magazine must auto-reload,
				# even if a recently fired active magazine is still healthy.
				a.ammo[2] = 0
				w.reserves[2] = 5
				w.reloads[2] = 0.0
			if phase == 127: correct(a)
			if phase == 169: w.switch_to(2)
			if phase == 197: w.collect_ammo_pack()
			if phase == 211: w.reload_weapon(6)
			a.order_fire = phase < 80 or phase >= 146
			a.order_secondary = phase >= 80 and phase < 165
			a.guarding = phase in [24, 25, 125, 176]
			a.stun_remaining = 0.05 if phase == 218 else 0.0
			# Tick lengths straddle the 75 ms cooldown and include overshoot.
			w.step([1.0 / 60.0, 0.075, 0.118, 0.013][tick % 4])
		compare(pair, tick)
	check(fired_counts[0] == fired_counts[1] and fired_counts[0] > 100, "single channel sample")
	world.queue_free()
	await process_frame
	await process_frame
	print("DENSE WEAPON PARITY ", checks, " checks, ", fired_counts, " shots, ", failures, " failures")
	quit(1 if failures else 0)
