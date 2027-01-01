extends SceneTree

# Real player and AI, plus independent expected values for both. Each actor
# receives the same mid-tick corrections, including imposed stun and burn.
# Keep the event log in order: final values cannot distinguish a missing cue.
var failures := 0
var checks := 0
var events := [[], []]
var landings := [[], []]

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
	check(var_to_bytes(actual) == var_to_bytes(expected), "%s player %s AI %s" % [label, actual, expected])
	check(events[0] == events[1], label + " event order")
	for log in events: log.clear()

func capture(_actor, event, data, index: int) -> void:
	events[index].append(event)
	if event == "landing": landings[index].append(data.height)

# Every projected field must be published immediately, including during
# replication callbacks. Isolate two instances with an identical class.
func check_binding(kernel) -> void:
	var instance = kernel.get_script().new()
	var values: Dictionary = instance.view
	for key in values.keys():
		var original = instance.get(key)
		var other = kernel.get(key)
		var sample
		match typeof(original):
			TYPE_BOOL: sample = not original
			TYPE_INT: sample = 17
			TYPE_FLOAT: sample = 42.125
			TYPE_VECTOR2: sample = Vector2(3, -2)
			_:
				check(false, "missing test for " + str(key))
				continue
		check(values[key] == original, str(key) + " initial projection")
		instance.set(key, sample)
		check(instance.get(key) == sample and values[key] == sample, str(key) + " synchronous update")
		check(kernel.get(key) == other, str(key) + " isolated between units")

func weapon_binding(arsenal) -> void:
	var kernel = arsenal.native_kernel
	for field in ["combo", "combo_age", "switch_remaining", "charge_slot", "charge", "channel_remaining"]:
		var old = arsenal.get(field)
		arsenal.set(field, 2)
		check(kernel.get(field) == 2, field + " scene write")
		kernel.set(field, old)
		check(arsenal.get(field) == old, field + " managed write")

func contract(kernel) -> void:
	# Explicit numeric checks also catch a regression shared by both actors.
	var replica = kernel.get_script().new()
	replica.invulnerable = 0.125
	replica.tackle_remaining = 0.5
	replica.advance_replica(0.25)
	check(replica.invulnerable == 0 and replica.sim_time == 0.25 and replica.tackle_remaining == 0.5,"replication advances protection without predicting input")
	check(kernel.recover(0.125,0.125,0,true,1,950,0,0,true,500,3) == PackedFloat64Array([0,3,0,0,0,0,0,0]),"knockdown recovery grace")
	check(kernel.recover(0.125,0,1,false,0.01,200,0.25,0.125,true,500,3) == PackedFloat64Array([0,0.875,0,0,137.5,0.125,0,50]),"DP recovery and burn pulse")
	check(kernel.recover(0.5,0,0,false,0,0,0.125,0,false,500,3) == PackedFloat64Array([0,0,0,0,0,0,0,0]),"replica never deals burn damage")
	check(kernel.recover(0.5,0,0,false,0,0,0.125,0,true,500,3) == PackedFloat64Array([0,0,0,0,0,0,0,25]),"partial final burn")
	check(kernel.system_input(0.25,0.75,1,true) == PackedFloat64Array([0.25,0]),"new skill resets charge")
	check(kernel.system_input(0.25,0.75,1,false) == PackedFloat64Array([1,1]),"full charge")
	check(kernel.system_available(true,true,true,5,500,0,0,0,false,false,false),"ejection during boost")
	check(not kernel.system_available(false,true,true,5,500,0,0,0,false,false,false),"other skills locked during boost")
	check(kernel.system_heal(60,100,0.25,true)==85 and kernel.system_heal(90,100,0.25,true)==100,"purge healing cap")
	check(kernel.detonation_time(0.01,0.05)==0.0,"detonation cannot skip zero")
	check(kernel.evasion_heat(1,0,10,10,0,false,true,false,80,100,125)==100,"last roll exhausts boost")
	check(kernel.evasion_heat(1,0,9,10,0,false,true,false,0,100,125)<0,"corrected evasion still locked locally")
	var hit: PackedFloat64Array = kernel.resolve_hit({"shell":100,"beam":100},{"beam":20},{"shell":{"flat":20}},0,1,1,false,false,false,NAN,175)
	check(hit == PackedFloat64Array([200,0.6,0,25]),"beam fraction and shield overflow")

	for kind in ["shell","beam"]:
		var amount := {kind: 1150.0}
		var defense := {kind: {"percent": 12.5, "flat": 130.0}}
		var bonuses := {kind: 10.0}
		for flat in [0.0,130.0,2000.0]:
			defense[kind].flat = flat
			var direct: PackedFloat64Array = kernel.resolve_hit(amount,bonuses,defense,5,0.8,1.25,true,true,false,NAN,350)
			var mixed := amount.duplicate()
			mixed["shellAP"] = 0.0
			check(direct == kernel.resolve_hit(mixed,bonuses,defense,5,0.8,1.25,true,true,false,NAN,350),
				"ordinary %s matches mixed payload with live defense %f" % [kind,flat])

	# Check the mutable, scene-facing transitions too. The same objects are
	# written by reconciliation while a skill or a burn pulse is in progress.
	replica.hp = 100
	replica.invulnerable = 0
	replica.shield_hp = 60
	var blocked: PackedFloat64Array = replica.resolve_contact({"shell":80},{},{},{},0,1,false,true,true,NAN,100,null,{},Vector2.LEFT)
	check(blocked == PackedFloat64Array([1,80,100,1,20]) and replica.shield_hp == 0 and replica.hp == 80,"rear critical cannot pierce a shield")
	check(replica.ignite(0.5) and not replica.ignite(0.125),"weaker burn cannot reset duration")
	replica.advance_health(0.25,false,500,3)
	check(replica.hp == 80 and replica.burn_remaining == 0.25,"replica burn is cosmetic")
	replica.advance_health(0.25,true,500,3)
	check(replica.hp == 30 and not replica.recovery_pending,"authority drains the final pulse")
	replica.activate_system(2.0,3.0,false,false,true,0.25,100,true)
	check(replica.hp == 55 and replica.skill_snapshot() == [0.0,2.0,5.0,0.0,"",2.0,false,false,0.0],"activation and wire order")
	check(replica.advance_system(2.0,true,100,0,0.1,false,false,false,true) == 2 and replica.detonation_remaining == -1,"self-destruction precedes expiry")
	replica.reset_skills()
	check(replica.skill_snapshot() == [0.0,0.0,0.0,0.0,"",-1.0,false,false,0.0] and not replica.skill_held,"fresh deployment has no prior skill input")

func hit_sequence(a) -> void:
	# Each callback sees a different committed state. Daze and extended stun
	# must both be emitted, in that order, before the generic hit notification.
	events[0].clear()
	var weapon := {"damage":1,"damageProfile":{"direct":{"dp":750}},"statusStun":1.5,"partBreakModifier":0.0}
	a.apply_weapon_hit(weapon,a.position,null)
	check(events[0] == ["daze","stun","hit"] and a.stun_remaining == 1.5 and a.dp == 750,"daze then stronger stun")
	a.health.step(1.5)
	check(a.dp == 0 and a.health.dp_delay == 0 and a.visual.state_clip.is_empty(),"stun clears at boundary")
	events[0].clear()
	weapon.damageProfile.direct.dp = 1200
	a.apply_weapon_hit(weapon,a.position,null)
	check(events[0] == ["stagger","hit"] and a.health.knocked_down and a.stun_remaining == 2.0,"knockdown clips DP")
	a.health.step(2.0)
	check(a.health.protection == 3.0 and not a.health.knocked_down and a.dp == 0,"post-knockdown protection")
	events[0].clear()
	a.apply_weapon_hit(weapon,a.position,null)
	check(events[0] == ["hit"] and a.stun_remaining == 0.0 and a.dp == 0,"protection blocks DP and stun")
	events[0].clear()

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
	kernel.cooldowns(0.1, 2.5, 4.25, 7)
	check(prior == PackedFloat64Array([0.5, 1.5, 2.5]), "prior result survives another transition")
	contract(kernel)
	check_binding(kernel)
	weapon_binding(pair[0].arsenal)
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
		for a in pair:
			# Fixed defenses isolate damage rules from future catalog balance.
			a.configure(session.default_config("RGM_79"))
			a.model = a.model.duplicate(true)
			a.model.unit.defenses = {"shell":{"percent":25.0,"flat":0.0}}
			a.model.unit.shield = {"defenses":{}}
			a.model.unit.duel.merge({"dpMax":1000,"dazeThresholdRate":0.75,"dazeDuration":1.0,
				"staggerDuration":2.0,"staggerRecoveryProtectionDuration":3.0},true)
			a.invulnerable = 0.0
		hit_sequence(pair[0])
		pair[0].restore()
		pair[0].invulnerable = 0.0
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
			# 35.5 and 87 shell components take 25% resistance, 118.5 beam
			# passes unchanged. Shield has no resistance. Round before evasion.
			var target = pair[0]
			var shielded := i%7 == 0 and i%9 != 0
			var amount := 34.5 if i%9 == 0 else roundf((241.0 if shielded else 210.375)*(0.75 if i%3 == 0 else 1.0))
			if i%5 == 0: amount *= 0.5
			var lost := maxf(0,amount-210) if shielded else amount
			check(target.hp == target.attributes.hp-lost,"mixed damage #%d"%i)
			if shielded:
				var expected_events := ["shieldHit","shieldBreak"] if amount >= 210 else ["shieldHit"]
				check(target.shield_hp == maxf(0,210-amount) and events[0] == expected_events,"shield overflow order #%d"%i)
			else:
				check(events[0].back() == "hit","hull hit order #%d"%i)
			compare(pair, "hit %s/%d" % [authority, i])
			var previous: float = target.hp
			var slice := minf(target.burn_remaining,intervals[i%intervals.size()])
			var accrued: float = target.health.burn_tick + slice
			var pulse: bool = authority and slice > 0 and (accrued >= 0.25 or target.burn_remaining == slice)
			for a in pair: a.health.step(intervals[i % intervals.size()])
			check(target.hp == previous-(200.0*accrued if pulse else 0.0),"burn accounting #%d"%i)
			check(events[0] == (["burn"] if pulse else []),"burn notification #%d"%i)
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
			var elapsed := minf(i+1,80)/60.0 + maxi(i-79,0)*0.25
			var skills = pair[0].abilities
			var expected_cooldown := 0.0 if i < 59 else 106.0-elapsed
			check(absf(skills.cooldown-expected_cooldown)<0.0000001,"boost cooldown #%d"%i)
			check(absf(skills.form_cooldown-maxf(0,1.05-elapsed))<0.0000001,"form cooldown #%d"%i)
			if i < 59: check(absf(skills.charge-elapsed)<0.0000001,"charging #%d"%i)
			if i == 59: check(events[0] == ["systemStart"] and skills.remaining == 15.0,"full boost start")
			if i == 132: check(events[0] == ["stun","systemEnd"] and skills.active.is_empty(),"EXAM interruption")
			var drain := 0.025*0.25*clampi(i-124,0,8) if authority else 0.0
			check(absf(pair[0].hp-pair[0].attributes.hp*(1.0-drain))<0.000001,"authority-only EXAM drain #%d"%i)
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
		var current = pair[0]
		check(absf(current.entry_remaining-maxf(0,0.75-(i+1)*0.05))<0.000001,"drop time #%d"%i)
		# The pending tackle starts only after entry. Its short boost makes a
		# second ground contact, with a 4-unit descent instead of the 59-unit drop.
		var expected_landings := [] if i < 14 else ([59.0] if i < 20 else [59.0,4.0])
		check(landings[0] == expected_landings and landings[1] == expected_landings,
			"entry and tackle landings #%d got %s" % [i,landings])
		if i >= 24:
			var elapsed := (i-23)*0.05
			check(absf(current.death_age-elapsed)<0.000001 and absf(current.respawn_remaining-(10-elapsed))<0.000001,"wreck clocks #%d"%i)
		compare(pair, "lifecycle %s" % i)
	check(pair[0].exploded,"wreck exploded")
	world.queue_free()
	await process_frame
	await process_frame
	print("UNIT STATE PARITY ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)
