extends "res://tests/managed_weapons_revision.gd"
# A stable loadout and a frequently corrected replica must agree even at
# uneven frame intervals. The expected total was recorded before migration.
func check_command_sequence(a, session) -> void:
	# These assertions use independent clock/round expectations, not two
	# instances of the same controller. Keep the long trace totals separate.
	for c in a.fired.get_connections(): a.fired.disconnect(c.callable)
	setup(a, session.default_config("RGM_79"))
	var w = a.arsenal
	var emitted := []
	a.fired.connect(func(_a, _origin, _direction, payload): emitted.append(payload.runtime_slot))
	a.order_fire = true
	a.order_secondary = false
	w.step(0.01)
	check(w.jobs.size() == 1 and emitted.is_empty() and a.ammo[0] == 5, "trigger queues before discharge")
	a.clash = {"test":true}
	w.step(0.1)
	check(w.jobs.size() == 1 and emitted.is_empty() and is_equal_approx(w.weapon_ready[0], 0.075), "clash pauses weapon clocks")
	a.clash.clear()
	# A long tick crosses two 75 ms deadlines. Neither delayed discharge
	# may spend a round in advance, including after owner correction.
	w.jobs = w.jobs.duplicate(true)
	w.step(0.171)
	check(emitted == [0] and w.jobs.size() == 2 and a.ammo[0] == 4, "fractional cadence queues both rounds")
	check(is_equal_approx(w.weapon_ready[0], 0.054), "carry preserves 54 ms until the next shot")
	a.order_fire = false
	w.step(0.001)
	check(emitted == [0,0,0] and a.ammo[0] == 2 and w.jobs.is_empty(), "each corrected job discharges exactly once")
	w.switch_to(3)
	check(a.slot == 3 and is_equal_approx(w.switch_remaining, 0.105), "draw time enforced on selected slot")
	w.step(0.105)
	a.order_fire = true
	w.step(0.31)
	check(w.charge_slot == 3 and w.charge >= 0.3 and w.jobs.is_empty(), "held full charge waits for release")
	a.stun_remaining = 0.1
	w.step(0.01)
	check(w.charge_slot == -1 and w.charge == 0 and emitted.size() == 3, "stun cancels charge without spending ammo")

func check_clock_edits(a, session) -> void:
	setup(a, session.default_config("RGM_79"))
	var w = a.arsenal
	a.order_fire = false
	a.order_secondary = false
	# Start with one warm timer, then move the same remaining duration to
	# another slot. Tracking the number or sum of active timers is insufficient.
	w.weapon_ready[0] = 0.5
	w.native_kernel.advance(0.125)
	check(w.weapon_ready[0] == 0.375 and a.cooldown == 0.375, "native tick publishes current cooldown")
	w.weapon_ready[0] = 0.0
	w.weapon_ready[2] = 0.375
	w.weapon_ready[7] = 0.25
	w.native_kernel.advance(0.125)
	check(a.cooldown == 0 and w.weapon_ready[2] == 0.25, "in-place correction changes running slot")
	var previous: Array = w.weapon_ready
	w.weapon_ready = previous.duplicate()
	w.native_kernel.advance(0.125)
	check(previous[2] == 0.25 and w.weapon_ready[2] == 0.125, "equal-value handover writes only to replacement")
	check(w.weapon_ready[7] == 0.25, "hidden slot does not advance")
	w.activate_slot(7)
	w.native_kernel.advance(0.125)
	check(w.weapon_ready[7] == 0.125 and w.weapon_ready[2] == 0, "newly visible slot rejoins the clock pass")
	# A draw edits one tracked timer. A correction to another slot before
	# the next tick must still rebuild that slot without losing the draw.
	w.switch_to(2)
	w.weapon_ready[0] = 0.50
	w.step_timers(0.05)
	check(is_equal_approx(w.weapon_ready[2], 0.055) and is_equal_approx(w.weapon_ready[0], 0.45),
		"draw and independent in-place correction advance in the same tick")
	# A network panel refresh can precede the next weapon tick. Read only
	# the replacement columns and leave all timers and ammunition untouched.
	replace_columns(a)
	w.weapon_ready[2] = 0.25
	w.reloads[2] = 0.125
	w.heats[2] = 71.0
	w.locked[2] = true
	w.jobs = [{"payload":{"locksActions":false}}]
	var rounds: int = a.ammo[2]
	a.publish_weapon_state()
	check(a.cooldown == 0.25 and a.reload_remaining == 0.125 and a.heat == 71.0 and a.overheated and a.burst_left == 1,
		"panel reads current columns before any simulated tick")
	check(a.ammo[2] == rounds and w.weapon_ready[2] == 0.25 and w.reloads[2] == 0.125,
		"panel refresh does not simulate or discharge a round")

func check_ordered_batch(pair: Array, grid, session) -> void:
	for actor in pair:
		setup(actor, session.default_config("RGM_79"))
	var first = pair[0]
	var second = pair[1]
	var w = first.arsenal
	var other = second.arsenal
	first.ammo[0] = 1
	w.reserves[0] = 9
	w.reloads[0] = 0.125
	w.weapon_ready[2] = 0.5
	w.heats[3] = 48.0
	other.weapon_ready[0] = 0.75
	other.heats[3] = 40.0
	other.locked[3] = true
	# Import the edits but do not advance the authored clocks.
	w.step_timers(0.0)
	other.step_timers(0.0)
	var observed := []
	first.feedback.connect(func(_owner, event, _data):
		if event != "reloadEnd": return
		observed.append([first.ammo[0], w.reserves[0], w.weapon_ready[2], w.heats[3], other.weapon_ready[0]])
		# Correct a later slot and a later actor while their results are pending.
		w.weapon_ready[2] = 1.0
		w.heats[3] = 60.0
		replace_columns(second)
		other.heats[3] = 4.0
	, CONNECT_ONE_SHOT)
	var previous_heat: Array = other.heats
	var applied: int = grid.weapon_slots_applied
	grid.PrepareWeapons(0.125)
	w.step_timers(0.125)
	check(observed == [[5,5,0.5,48.0,0.75]], "reload feedback sees no future slot or later actor clocks")
	check(w.weapon_ready[2] == 0.875 and w.heats[3] == 58.5, "later slot resamples after a feedback edit")
	check(other.weapon_ready[0] == 0.75 and previous_heat[3] == 40.0, "pending batch cannot publish another actor early")
	other.step_timers(0.125)
	grid.EndWeapons()
	check(other.weapon_ready[0] == 0.625 and other.heats[3] == 0.0 and not other.locked[3],
		"replacement gets one tick and its corrected heat unlocks")
	check(grid.weapon_slots_applied == applied + 2, "only the unedited rows consume precomputed values")

func check_batch_feed(a, grid, session) -> void:
	for c in a.fired.get_connections(): a.fired.disconnect(c.callable)
	setup(a, session.default_config("RGM_79"))
	var w = a.arsenal
	var emitted := []
	a.fired.connect(func(_a, _origin, _direction, payload): emitted.append([payload.runtime_slot, a.ammo[0]]))
	a.order_fire = false
	a.order_secondary = false
	a.ammo[0] = 1
	w.reserves[0] = 9
	w.reloads[0] = 0.125
	w.step_timers(0.0)
	grid.PrepareWeapons(0.125)
	w.reserves[0] = 2
	w.step(0.125)
	grid.EndWeapons()
	check(a.ammo[0] == 3 and w.reserves[0] == 0 and w.reloads[0] == 0, "reload uses corrected reserve at commit")
	a.order_fire = true
	w.step(0.001)
	check(w.jobs.size() == 1 and emitted.is_empty(), "first round waits for next tick")
	a.guarding = true
	w.step(0.075)
	check(a.ammo[0] == 3 and emitted.is_empty() and w.jobs.is_empty(), "guard blocks a pending round without payment")
	a.guarding = false
	w.step(0.001)
	check(w.jobs.size() == 1, "held fire resumes after guard")
	grid.PrepareWeapons(0.075)
	a.ammo[0] = 0
	w.step(0.075)
	grid.EndWeapons()
	check(emitted.is_empty() and a.ammo[0] == 0 and w.jobs.is_empty(), "same-frame correction denies queued and held fire")
	w.reserves[0] = 4
	w.step(0.001)
	check(is_equal_approx(w.reloads[0], 0.27), "reserve-only supply re-enables automatic reload")
	w.step(0.27)
	check(a.ammo[0] == 4 and w.reserves[0] == 0 and w.jobs.size() == 1, "fresh magazine enables held trigger immediately")
	a.order_fire = false
	w.step(0.001)
	check(emitted == [[0,3]], "shot listener sees a single debit before emission")

func check_fire_rows(pair: Array, grid, session) -> void:
	for actor in pair:
		for c in actor.fired.get_connections(): actor.fired.disconnect(c.callable)
		setup(actor, session.default_config("RGM_79"))
		actor.order_fire = true
		actor.order_secondary = false
	var a = pair[0]
	var b = pair[1]
	var sequence := []
	var rows: int = grid.weapon_rows_scheduled
	var requests: int = grid.weapon_requests_scheduled
	a.fired.connect(func(_owner, _origin, _direction, _payload): sequence.append(0))
	b.fired.connect(func(_owner, _origin, _direction, _payload):
		sequence.append(1)
		a.order_fire = false
		a.arsenal.weapon_ready[0] = 0.25
	)
	# Use the reverse order on purpose. The first synchronous listener
	# changes the other seat after requests have already been projected.
	var reversed := PackedInt32Array([1,0])
	grid.PrepareWeapons(0.01)
	grid.fire_rows(reversed, 0.01)
	grid.EndWeapons()
	check(grid.weapon_rows_scheduled == rows + 2 and grid.weapon_requests_scheduled == requests + 2,
		"both main requests scheduled in one batch")
	check(sequence.is_empty() and a.burst_left == 1 and b.burst_left == 1, "batch publishes delayed jobs")
	grid.PrepareWeapons(0.075)
	grid.fire_rows(reversed, 0.075)
	grid.EndWeapons()
	check(sequence == [1,0], "discharge follows supplied roster order, including ties")
	check(a.burst_left == 0 and not a.arsenal.primary_held and is_equal_approx(a.cooldown, 0.175),
		"earlier listener cancels later repeat and replaces its clock")
	check(b.burst_left == 1 and b.arsenal.primary_held and a.ammo[0] == 4 and b.ammo[0] == 4,
		"independent automatic trigger consumes only the due shot")
	b.order_fire = false
	grid.PrepareWeapons(0.01)
	grid.fire_rows(PackedInt32Array([1]), 0.01)
	grid.EndWeapons()
	check(sequence == [1,0,1] and b.ammo[0] == 3 and b.burst_left == 0,
		"one-row fence retires the last committed round on button-up")

func check_private_columns(a, grid, session) -> void:
	for c in a.fired.get_connections(): a.fired.disconnect(c.callable)
	for c in a.feedback.get_connections(): a.feedback.disconnect(c.callable)
	setup(a, session.default_config("RGM_79"))
	a.order_secondary = false
	a.order_fire = true
	var w = a.arsenal
	var rows := PackedInt32Array([0])
	for i in 2:
		grid.PrepareWeapons(0.01)
		grid.fire_rows(rows, 0.01)
		grid.EndWeapons()
		a.order_fire = false
	var ready_bit: int = w.get_script().Column.READY
	var cols: int = w.native_kernel.exposed_columns
	check(w.native_kernel.rounds_left(0) == 4 and w.native_kernel.has_round(0)
		and w.native_kernel.in_stock(0) and w.native_kernel.reload_time(0) == 0.0,
		"AI sees the current magazine even while its firing clock is running")
	check(not w.native_kernel.prepare_supply() and w.native_kernel.exposed_columns == cols,
		"inventory scan retains private columns")
	var snapshot: Array = w.snapshot_columns()
	check((cols & ready_bit) == 0 and w.native_kernel.exposed_columns == cols,
		"queued automatic fire and network snapshot leave private clocks managed")
	check(is_equal_approx(snapshot[0][0], 0.065), "snapshot flushes the latest unpublished timer")
	snapshot[0][0] = 8.0
	var clock: Array = w.weapon_ready
	var rounds: Array = a.ammo
	var reserve: Array = w.reserves
	check(is_equal_approx(clock[0], 0.065) and rounds[0] == 4, "first alias sees real state, not a changed snapshot")
	w.step_timers(0.01)
	# Keep references across several steps without asking for the property again.
	clock[0] = 0.75
	rounds[0] = 0
	reserve[0] = 4
	check(not w.native_kernel.has_round(0) and w.native_kernel.in_stock(0)
		and w.native_kernel.rounds_left(0) == 0, "AI sees a correction before the clock pass")
	w.step(0.25)
	check(is_equal_approx(clock[0], 0.50) and is_equal_approx(a.reload_remaining, 0.27),
		"retained aliases invalidate both pending time and feed")
	w.step(0.27)
	check(rounds[0] == 4 and reserve[0] == 0, "reload publishes to original ammo and reserve aliases")
	var locked: Array = w.locked
	var loading: Array = w.reloads
	locked[0] = true
	check(not w.native_kernel.has_round(0), "AI observes a retained overheat lock")
	locked[0] = false
	loading[0] = 0.125
	check(not w.native_kernel.has_round(0) and w.native_kernel.reload_time(0) == 0.125,
		"pose and AI see the same corrected reload before the next combat tick")
	loading[0] = 0.0
	rounds[0] = 0
	reserve[0] = 4
	check(not w.native_kernel.prepare_supply() and loading[0] > 0.0,
		"AI starts a reload on an empty corrected magazine")

	w.reset()
	clock[0] = 9.0
	rounds[0] = 0
	check(w.native_kernel.exposed_columns == 0 and w.weapon_ready[0] == 0.0 and a.ammo[0] == 5,
		"replacement kit discards previous aliases and observations")

func check_pending_rounds(a, session) -> void:
	for c in a.fired.get_connections(): a.fired.disconnect(c.callable)
	for c in a.feedback.get_connections(): a.feedback.disconnect(c.callable)
	setup(a, session.default_config("RGM_79"))
	var w = a.arsenal
	a.order_fire = false
	a.order_secondary = false
	var events := []
	var aliases := []
	check(w.trigger(2) and not w.native_kernel.published_jobs, "windup starts without a script queue")
	w.clear_pending()
	check(not w.has_pending() and not w.native_kernel.published_jobs, "cancelled burst stays private")
	w.reset()
	check(w.trigger(2) and not w.channeling(), "second burst has no channel lock")
	var live: Dictionary = w.first_pending().payload
	live.locksActions = true
	live.symmetricWrist = true
	check(w.channeling(), "a live payload edit changes movement immediately")
	w.wrist_active = true
	w.interrupt_wrist()
	check(not w.has_pending() and not w.native_kernel.published_jobs, "arm damage removes private wrist rounds")
	w.reset()
	a.fired.connect(func(_a, _origin, _direction, payload):
		events.append([payload.runtime_slot, w.native_kernel.rounds_left(2)])
		if events.size() == 1:
			var queue: Array = w.jobs
			aliases.append(queue)
			check(queue.size() == 3 and queue[0].remaining <= 0.0, "first read in fired signal includes the paying round")
			check(is_equal_approx(queue[1].remaining, 0.135), "other jobs retain their advanced time")
			queue[1].remaining = 0.5
	)
	check(w.trigger(2) and w.has_pending() and not w.native_kernel.published_jobs,
		"an ordinary burst starts in the native scheduler")
	w.step(0.01)
	check(events.is_empty() and a.burst_left == 3 and is_equal_approx(w.first_pending().remaining, 0.025),
		"windup view follows the live first round")
	var preview: Array = w.snapshot_columns()[1]
	check(preview.size() == 3 and not preview[0].payload.locksActions,
		"replication projects each pending job without exposing mutable entries")
	check(not w.native_kernel.published_jobs and not w.channeling(), "read-only effect query leaves private queue intact")
	w.step(0.04)
	check(events == [[2,4]] and aliases.size() == 1 and aliases[0].size() == 2,
		"muzzle handover removes only the paid job from the published array")
	w.step(0.14)
	check(events == [[2,4],[2,3]] and aliases[0].size() == 1,
		"an edit during discharge postpones only the edited round")
	aliases[0][0].payload.locksActions = true
	check(w.channeling() and w.action_locked(), "mutable payload lock is seen immediately")
	aliases[0][0].remaining = 0.01
	w.step(0.02)
	check(events == [[2,4],[2,3],[2,2]] and aliases[0].is_empty() and not w.has_pending(),
		"external correction releases exactly one remaining round")
	aliases[0].append({"payload":{"symmetricWrist":true}})
	aliases[0].append({"payload":{"symmetricWrist":false}})
	w.wrist_active = true
	w.interrupt_wrist()
	check(aliases[0].size() == 1 and not aliases[0][0].payload.symmetricWrist, "only wrist job cancelled")
	w.clear_pending()
	check(aliases[0].is_empty(), "external array observes clear")

func check_worker_batch(world, grid, session) -> void:
	# This roster reaches the threaded dispatch threshold. A listener on the
	# first discharge changes the last row after its request was calculated.
	var indices := PackedInt32Array()
	var sequence := []
	var last = world.actors.back()
	for i in world.actors.size():
		var actor = world.actors[i]
		for connection in actor.fired.get_connections(): actor.fired.disconnect(connection.callable)
		for connection in actor.feedback.get_connections(): actor.feedback.disconnect(connection.callable)
		setup(actor, session.default_config("RGM_79"))
		actor.order_fire = true
		actor.order_secondary = false
		actor.fired.connect(func(owner, _origin, _direction, _payload):
			if sequence.is_empty():
				last.order_fire = false
				last.arsenal.weapon_ready[0] = 0.25
			sequence.append(owner.actor_id)
		)
		indices.append(i)
	grid.start_simulation()
	var before: int = grid.worker_batches
	for delta in [0.01, 0.075]:
		grid.PrepareWeapons(delta)
		grid.fire_rows(indices, delta)
		grid.EndWeapons()
	check(indices.size() >= 16 and grid.worker_batches >= before + 2, "weapon rows dispatched on worker")
	check(PackedInt32Array(sequence) == indices, "worker discharges commit in roster order")
	check(last.ammo[0] == 4 and last.burst_left == 0 and is_equal_approx(last.cooldown, 0.175),
		"last seat retains corrected clock and no automatic repeat")
	check(world.actors[1].burst_left == 1, "untouched seat queues its next round")

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("TRAINING")
	session.room.team_size = 8
	session.room.enemies = 8
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled = false
	var pair := [world.player, world.actors[1]]
	check_pending_rounds(pair[1], session)
	for k in 2:
		var a = pair[k]
		check(a.arsenal.native_kernel != null, "managed weapons required")
		for c in a.fired.get_connections(): a.fired.disconnect(c.callable)
		for c in a.feedback.get_connections(): a.feedback.disconnect(c.callable)
		a.fired.connect(shot.bind(k))
		a.feedback.connect(feedback.bind(k))
		setup(a, session.default_config("RGM_79"))
		a.arsenal.select_secondary(6)
	var grid = world.spatial.native_grid
	var prepared: int = grid.weapon_slots_prepared
	var applied: int = grid.weapon_slots_applied
	for tick in 1200:
		var dt: float = [1.0 / 60.0, 0.075, 0.118, 0.013][tick % 4]
		# First seat consumes the dense result. The second uses the same
		# integration formula on demand, after the batch has been closed.
		# Writes below deliberately happen after speculative integration.
		grid.PrepareWeapons(dt)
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
			if a == pair[1]:
				replace_columns(a)
				w.jobs = w.jobs.duplicate()
			if a == pair[0]:
				grid.fire_rows(PackedInt32Array([0]), dt)
				grid.EndWeapons()
			else: w.step(dt)
			if phase >= 40 and phase < 127:
				check(w.weapon_ready[7] == 0.201, "disabled slot remains frozen")
		compare(pair, tick)
	check(grid.weapon_slots_applied > applied + 500, "real roster consumes prepared weapon clocks")
	check(grid.weapon_slots_prepared > prepared + grid.weapon_slots_applied - applied,
		"skipped seat remains uncommitted")
	check(fired_counts == [242,242], "historical 1200-step single channel count")
	check_command_sequence(pair[0],session)
	check_clock_edits(pair[1],session)
	check_ordered_batch(pair, grid, session)
	check_batch_feed(pair[0], grid, session)
	check_fire_rows(pair, grid, session)
	check_private_columns(pair[0], grid, session)
	check_worker_batch(world, grid, session)
	world.queue_free()
	await process_frame
	await process_frame
	print("DENSE WEAPON PARITY ", checks, " checks, ", fired_counts, " shots, ", failures, " failures")
	quit(1 if failures else 0)
