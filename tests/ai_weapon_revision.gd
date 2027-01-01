extends "res://tests/managed_weapons_revision.gd"

# AI, handover and the local player all use the same weapon scheduler.
# A simultaneous reload must expose the intermediate state of each slot.
func on_reload(a, event, data, side: int) -> void:
	feedback(a, event, data, side)
	if event == "reloadEnd":
		var w = a.arsenal
		pulses[side].append([a.ammo.duplicate(), w.reserves.duplicate(), w.weapon_ready.duplicate(),
			w.reloads.duplicate(), w.heats.duplicate(), w.locked.duplicate()])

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
		check(a.arsenal.native_kernel != null, "managed controller required")
		for c in a.fired.get_connections(): a.fired.disconnect(c.callable)
		for c in a.feedback.get_connections(): a.feedback.disconnect(c.callable)
		a.fired.connect(shot.bind(k))
		a.feedback.connect(on_reload.bind(k))
		setup(a, session.default_config("RGM_79"))
		a.arsenal.select_secondary(6)
	var intervals := [1.0 / 60.0, 0.075, 0.118, 0.0025, 0.013, 0.025, 0.045]
	for tick in 1600:
		var phase := tick % 320
		for k in 2:
			var a = pair[k]
			var w = a.arsenal
			# Simulate a brief ownership hand-off in both directions.
			if k == 1:
				a.owner_peer = 2 if phase >= 141 and phase <= 168 else 0
				if phase == 141 or phase == 169: replace_columns(a)
			if phase == 0:
				w.resupply(8)
				w.switch_to(0)
				w.select_secondary(6)
			if phase == 27:
				# Corrected timer for a disabled weapon must not advance.
				w.weapon_ready[7] = 0.215
				w.weapon_ready[3] = 0.171
				w.locked[4] = true
				w.heats[4] = 100.0
			if phase == 45:
				a.ammo[2] = 0
				w.reserves[2] = 3
				w.reloads[2] = 0.0
			if phase == 82 or phase == 164: correct(a)
			if phase == 107:
				for j in [0, 2, 6]:
					a.ammo[j] = 0
					w.reserves[j] = 5
					w.reloads[j] = 0.003
			if phase == 130: w.switch_to(2)
			if phase == 180: w.select_secondary(4)
			if phase == 234: w.select_secondary(5)
			if phase == 260: w.switch_to(3)
			if phase == 295: w.collect_ammo_pack()
			a.order_fire = phase < 60 or phase >= 99 and phase < 185 or phase >= 240 and phase < 312
			a.order_secondary = phase >= 49 and phase < 127 or phase >= 180 and phase < 220 or phase >= 238 and phase < 271
			a.guarding = phase == 52
			a.stun_remaining = 0.1 if phase == 216 else 0.0
			w.step(intervals[tick % intervals.size()])
		compare(pair, tick)
	var native_steps: int = pair[0].arsenal.native_kernel.steps()
	check(native_steps > 320, "native clock path exercised")
	check(pair[1].arsenal.native_kernel.steps() == native_steps, "AI and player use identical scheduler")
	check(fired_counts == [355,355], "historical 1600-step shot count")
	for k in 2:
		var a = pair[k]
		setup(a, session.default_config("RGM_79"))
		var w = a.arsenal
		pulses[k].clear()
		for index in [0,2,6]:
			a.ammo[index] = 0
			w.reserves[index] = 5
			w.reloads[index] = 0.02
			w.weapon_ready[index] = 0.125
		w.step_timers(0.025)
		var log: Array = pulses[k]
		check(log.size() == 6, "one callback and snapshot per reload")
		if log.size() != 6: continue
		var order := [0,2,6]
		for n in 3:
			check(log[2*n] == ["reloadEnd",order[n]], "slot order during reload")
			var columns: Array = log[2*n+1]
			for j in 3:
				var slot: int = order[j]
				check(columns[0][slot] == (5 if j <= n else 0) and columns[1][slot] == (0 if j <= n else 5), "atomic magazine transfer")
				check(columns[2][slot] == (0.1 if j <= n else 0.125) and columns[3][slot] == (0.0 if j <= n else 0.02), "per-slot clock visibility")
	world.queue_free()
	await process_frame
	await process_frame
	print("AI WEAPON PARITY ", checks, " checks, ", native_steps, " kernel steps, ", fired_counts, " shots, ", failures, " failures")
	quit(1 if failures else 0)
