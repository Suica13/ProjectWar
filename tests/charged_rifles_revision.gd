extends SceneTree

const CASES := [
	# Unit, kit, weapon, ports, per-port damage, DP, charged DP, heat per pull.
	["FA_78_1", "standard", "EF_FA_78_1_BR_Charge", 2, 8000, 200, 200, 45],
	["RX_77_2", "kit_2", "EF_RX_77_2_BR", 1, 10000, 325, 475, 45],
	["RX_77_2", "kit_4", "EF_RX_77_2_BR", 1, 10000, 325, 475, 45],
	["RX_78_1", "beam_rifle", "EF_RX_78_1_BR", 1, 12500, 500, 750, 35],
]
const STEP := 1.0 / 60.0
var checks := 0
var failures := 0
var shots := []
var events := []

func _initialize(): call_deferred("run")

func check(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func run():
	load("res://scripts/training/training_session.gd").prepare()
	var session = root.get_node("Session")
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	world.suspended = false
	var a = world.player
	var arsenal = a.arsenal
	var codec = load("res://scripts/network/battle_codec.gd")
	var owner = load("res://scripts/network/owner_replication.gd")
	var replication = owner.new({"Codec":codec, "compact_inputs":true})
	var fx = load("res://scripts/components/beam_batch.gd").new()
	root.add_child(fx)
	a.fired.connect(func(_a, origin, _dir, shot): shots.append([origin, shot]))
	a.feedback.connect(func(_a, event, _data): events.append(event))
	for spec in CASES:
		var label: String = spec[0] + "/" + spec[1]
		a.configure(session.default_config(spec[0], spec[1]))
		a.set_deployment_pending(false)
		a.entry_remaining = 0
		a.stun_remaining = 0
		a.guarding = false
		a.order_aim = Vector2.RIGHT
		a.order_target = a.position + a.order_aim * 900
		var slot: int = a.weapon_ids.find(spec[2])
		check(slot in a.model.main_slots, label+" equipped")
		if slot not in a.model.main_slots: continue
		a.slot = slot
		a.visual.weapon_slot = slot
		a.visual.update_pose(0.01)
		var w: Dictionary = a.weapon_data(slot)
		check(w.fireMode=="charge" and w.chargeSeconds==2, label+" two-second charge")
		for full in [false, true]:
			arsenal.reset()
			events.clear()
			shots.clear()
			var reserve: int = arsenal.reserves[slot]
			a.order_fire = true
			for frame in (132 if full else 6): arsenal.step(STEP)
			check(shots.is_empty() and arsenal.reserves[slot]==reserve, label+" no discharge before release")
			check(events.count("chargeReady")==int(full), label+" one ready cue at full")
			fx.begin(16)
			check(fx.charge(a,slot,arsenal.charge,w) and fx.count==spec[3], label+" charging glow per muzzle")
			var before: int = world.projectiles.size()
			a.order_fire = false
			arsenal.step(STEP)
			# Release queues the charged payload. The following weapon tick emits it.
			check(arsenal.jobs.size()==1,label+" one release scheduled")
			arsenal.step(STEP)
			var count: int = spec[3]
			check(shots.size()==count and world.projectiles.size()==before+count, label+" projectile count on release")
			check(arsenal.reserves[slot]==reserve-1, label+" one reserve per pull")
			check(is_equal_approx(arsenal.heats[slot],spec[7]*(2 if full else 1)), label+" one heat cost per pull")
			var expected_damage: int = spec[4]*(2 if full else 1)
			var expected_dp: int = spec[6] if full else spec[5]
			for i in shots.size():
				var shot: Dictionary = shots[i][1]
				check(shot.damage==expected_damage and shot.damageComponents.beam==expected_damage, label+" emitted beam damage")
				check(shot.damageProfile.direct.dp==expected_dp, label+" emitted DP")
				check(shot.has("sound")==(i==0), label+" one firing sound")
				check(shots[i][0].is_equal_approx(a.visual.muzzle_position(slot,i)), label+" launch at individual muzzle")
				var wire = replication.shot_payload(a,shot)
				var copy = owner.resolve_shot(a,codec.unpack(codec.pack_bytes({"shot":wire})).shot,1)
				check(copy.damageComponents.beam==expected_damage and copy.damageProfile.direct.dp==expected_dp and copy.has("sound")==(i==0), label+" network round trip")
			if shots.size()==2: check(shots[0][0]!=shots[1][0],label+" distinct ports")
			check(w.damage==spec[4] and w.heat.perShot==spec[7], label+" no mutation of base stage")
		print(label, " ", w.name, " damage ", w.damage, "/", w.fullCharge.damage, " DP ", w.damageProfile.direct.dp, "/", w.fullCharge.dpDamage)
	var other = root.get_node("Catalog").model({"unit":"FA_78NT_1","kit":"standard"})
	var regular = other.weapons.filter(func(w): return w.id=="EF_FA_78_1_BR")
	check(regular.size()==1 and regular[0].get("chargeSeconds",0)==0, "other twin rifle remains uncharged")
	fx.queue_free()
	world.queue_free()
	await process_frame
	await process_frame
	print("CHARGED RIFLES ",checks," checks, ",failures," failures")
	quit(int(failures>0))
