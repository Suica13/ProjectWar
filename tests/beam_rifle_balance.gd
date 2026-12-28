extends SceneTree

var failures := 0
var shots: Array[Dictionary] = []

func _initialize(): call_deferred("run")

func check(ok: bool, label: String):
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func run():
	var armory = load("res://scripts/core/shared_armory.gd")
	var store = load("res://scripts/core/authored_catalog.gd")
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
	actor.fired.connect(func(_a, _p, _d, w): shots.append(w))
	var reference: Dictionary
	for spec in [
		["RX_79_G", "beam_rifle", "EF_GroundTypeBeamRifle"],
		["MS_06R_3S", "standard", "ZN_MS_17_BR"],
		["RX_77_2", "kit_2", "EF_RX_77_2_BR"],
		["MS_05SP", "kit_2", "ZN_LongRangeBeamSniperRifle"],
		["RGM_79_G_SP", "kit_2", "EF_LongRangeBeamSniperRifle"],
	]:
		session.unit_experience[spec[0]] = 16000
		actor.configure(session.default_config(spec[0], spec[1]))
		actor.entry_remaining = 0
		var slot := -1
		for i in actor.model.main_slots:
			if actor.weapon_data(i).id == spec[2]: slot = i
		check(slot >= 0, spec[0] + " equips " + spec[2])
		if slot < 0: continue
		actor.slot = slot
		var weapon: Dictionary = actor.weapon_data(slot)
		var saved: Dictionary = {}
		if spec[0] == "RX_77_2":
			# The editor stores tap damage on the shared projectile and the
			# charged override on the weapon. Read both before firing.
			saved = armory.weapon(store.read("res://data/library/weapons/%s/weapon.json" % spec[2]))
		if spec[0] == "RX_79_G":
			reference = weapon
		if spec[0] == "MS_06R_3S":
			for key in ["tuning", "heat", "damageComponents", "damageProfile", "fireMode", "targetModifiers"]:
				check(weapon[key] == reference[key], "R3S matches ground rifle " + key)
			check("Yellow" in weapon.projectile.texture and weapon.muzzle.mounts[0].layer == "ZN_MS_17_BR", "retains yellow shot and own muzzle")
		for full in ([false, true] if spec[0] == "RX_77_2" else [false]):
			shots.clear()
			actor.arsenal.weapon_ready[slot] = 0
			check(actor.arsenal.trigger(slot, full), spec[0] + " trigger")
			actor.arsenal.step(0.3)
			check(shots.size() == 1, spec[0] + " fires one shot")
			if shots.is_empty(): continue
			var shot := shots[0]
			if spec[0] == "RX_77_2":
				var stage: Dictionary = saved.fullCharge if full else saved
				check(shot.damage == stage.damage and shot.damageComponents == stage.damageComponents,
					"RX_77_2 %s matches editor damage %s" % ["charged" if full else "tap", stage.damage])
				continue
			var ap := 5000 if "Sniper" in spec[2] else 0
			var beam := 10000
			check(shot.damageComponents.beam == beam and shot.damageComponents.get("beamAP",0) == ap and shot.damage == beam + ap, "%s beam %d, AP %d" % [spec[0], beam, ap])
	world.queue_free()
	await process_frame
	await process_frame
	print("BEAM RIFLE failures=", failures)
	quit(failures)
