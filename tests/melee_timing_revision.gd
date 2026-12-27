extends SceneTree

var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", label)

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled = false
	await physics_frame
	var a = world.player
	var arsenal = a.arsenal
	for unit in ["RGM_79", "RGM_79_Commander", "RX_78NT_1"]:
		a.configure(session.default_config(unit))
		a.set_deployment_pending(false)
		a.entry_remaining = 0
		a.presentation_active = true
		a.slot = a.model.main_slots[0]
		var slot: int = a.slot
		var raw: Dictionary = a.model.weapons[slot]
		var first: Dictionary = raw.combos[0]
		var tail: float = (first.animationDuration - first.hitEnd) * 0.75
		if unit == "RX_78NT_1":
			# This unit shares the newly calibrated BF preset with GP01.
			check(is_equal_approx(raw.tuning.returnTime,0.75),"BF explicit backswing")
			tail = 0.75
		var count: int = raw.combos.size()
		print(unit," ",raw.id," stages=",count," tail=",tail," sub=",a.secondary_slot)
		check(count == (3 if unit == "RGM_79_Commander" else 2),unit+" combo count")
		var original := hash(raw.combos)
		for last in count:
			arsenal.reset()
			a.slot = slot
			check(arsenal.trigger(slot),unit+" start")
			for link in last:
				arsenal.combo_buffered = true
				arsenal.step(arsenal.current_stage().hitEnd + 0.09)
			check(arsenal.combo == last,unit+" buffered follow-up")
			var stage: Dictionary = arsenal.current_stage()
			var source: Dictionary = raw.combos[last]
			check(is_equal_approx(stage.hitEnd-stage.hitStart,source.hitEnd-source.hitStart),unit+" hit window")
			check(is_equal_approx(stage.animationDuration-stage.hitEnd,tail),unit+" shared backswing")
			check(is_equal_approx(stage.returnRate*tail,source.animationDuration-source.hitEnd),unit+" finish entire clip")
			if unit == "RX_78NT_1" and last == 0:
				check(is_equal_approx(stage.hitStart,0.14),"B windup")
				arsenal.combo_age = stage.hitStart
				a.visual.update_pose(0)
				check(is_equal_approx(a.visual.attack_time,source.sourceWindup),"B hit pose")
			arsenal.combo_age = stage.hitEnd
			arsenal.step(tail - 0.001)
			var gun: int = a.model.main_slots[1]
			arsenal.switch_to(gun)
			check(a.slot == slot and not arsenal.trigger(gun),unit+" cannot fire or switch early")
			var sub: int = a.secondary_slot
			if sub >= 0: check(not arsenal.trigger(sub),unit+" sub locked")
			arsenal.step(0.002)
			check(not arsenal.melee_active() and a.visual.attack_clip.is_empty(),unit+" exit pose")
			check(is_equal_approx(arsenal.weapon_ready[slot],1.0),unit+" one second cooldown")
			arsenal.switch_to(gun)
			check(a.slot == gun,unit+" switch unlocked")
			if sub >= 0: check(arsenal.trigger(sub),unit+" sub unlocked")
		check(hash(raw.combos) == original,unit+" reset leaves catalog unchanged")
	var dual = arsenal.timed_melee_weapon({"combos":[{"clip":"Common_Melee_Double_B","hitStart":0.2,"hitEnd":0.4,"animationDuration":1.32}]})
	check(is_equal_approx(dual.combos[0].hitStart,0.14),"double B windup")
	print("MELEE TIMING failures=",failures)
	world.queue_free()
	await process_frame
	quit(1 if failures else 0)
