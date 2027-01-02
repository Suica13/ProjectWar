extends SceneTree

var failures := 0
var contacts := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	if not ok:
		print("FAIL ", label)
		failures += 1

func on_contact(_actor, _origin, _direction, shot):
	if shot.has("melee_stage"): contacts += 1

func exercise_templates(controller):
	var source := {"combos":[{"clip":"", "additionalMovementBaseDistance":2.0,
		"hitStart":0.2, "hitEnd":0.4, "animationDuration":1.2}]}
	for suffix in ["B", "B_L", "B2", "B3", "Double_B", "B__Armory_Test", "A", "F", "Double_F", "Dash_A"]:
		source.combos[0].clip = "Common_Melee_" + suffix
		var result: Dictionary = controller.timed_melee_weapon(source)
		var bonus: bool = suffix in ["B", "B_L", "B2", "B3", "Double_B", "B__Armory_Test"]
		check(result.combos[0].additionalMovementBaseDistance == (2.5 if bonus else 2.0), suffix+" template bonus")
		check(source.combos[0].additionalMovementBaseDistance == 2.0, suffix+" source unchanged")
	for speed in [0.0, 0.5, 1.0, 8.0]:
		source.meleeSpeed = speed
		var result: Dictionary = controller.timed_melee_weapon(source)
		var actual := clampf(speed, 0.1, 5.0)
		check(is_equal_approx(result.recovery, 1.0 / actual) and is_equal_approx(result.combos[0].hitStart, 0.2 / actual), "speed bounds "+str(speed))
	var dagger: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/library/weapons/EF_BeamDagger_Double_DG/weapon.json"))
	dagger.meleeSpeed = 2.0
	var spin: Dictionary = controller.timed_melee_weapon(dagger).combos[0]
	check(is_equal_approx(spin.spinDuration, 0.18) and is_equal_approx(spin.hitEnd - spin.hitStart, spin.spinDuration), "spin sweep stays synchronized")
	var counter: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/library/weapons/MeleeCounter_dual_Lv1/weapon.json"))
	counter.meleeSpeed = 0.5
	var special: Dictionary = controller.timed_melee_weapon(counter)
	check(is_equal_approx(special.clashFinish.animationDuration, counter.clashFinish.animationDuration * 2), "finisher clock")
	check(is_equal_approx(special.counter.stage.hitStart, counter.counter.stage.hitStart * 2), "counter clock")

func prepare(actor, config, slot_number: int, speed: float):
	actor.configure(config)
	actor.set_deployment_pending(false)
	actor.entry_remaining = 0
	actor.presentation_active = true
	actor.slot = actor.model.main_slots[slot_number]
	actor.model = actor.model.duplicate(true)
	actor.model.weapons[actor.slot].meleeSpeed = speed
	actor.arsenal.reset()

func run():
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled = false
	var a = world.player
	var c = a.arsenal
	exercise_templates(c)
	prepare(a, session.default_config("RX_78NT_1"), 0, 2.0)
	var raw: Dictionary = a.model.weapons[a.slot]
	var original: Dictionary = c.timed_melee_weapon(raw.merged({"meleeSpeed":1.0},true), a.model.animations)
	c._begin_melee(a.slot,0)
	var stage: Dictionary = c.current_stage()
	check(is_equal_approx(stage.hitStart,0.07) and is_equal_approx(stage.hitEnd*2,original.combos[0].hitEnd), "B wind-up and hit clock")
	check(is_equal_approx(a.visual.attack_rate,original.combos[0].playbackRate*2), "rig rate")
	check(is_equal_approx(c.lunge_velocity().length(), 2*26*1.25*2/0.25), "B real lunge velocity")
	c.combo_age = stage.hitStart
	check(is_equal_approx(c.native_kernel.swing_time(), stage.sourceWindup), "same source contact pose")
	a.visual.advance_animation(0.02,true)
	a.visual.advance_animation(0.02,true)
	check(is_equal_approx(c.native_kernel.swing_time(),stage.sourceWindup+0.02*stage.playbackRate), "remote rig advances between snapshots")
	a.visual.advance_animation(0.3,true)
	check(is_equal_approx(c.native_kernel.visual_swing_age,stage.hitStart+0.15), "remote lead bounded during packet loss")
	check(is_equal_approx(c.combo_age,stage.hitStart), "presentation does not advance authority")
	a.visual.advance_animation(0.01)
	check(is_equal_approx(c.native_kernel.swing_time(),stage.sourceWindup), "control handoff drops visual lead")
	c.combo_age = stage.hitEnd
	c.combo_buffered = true
	c._step_melee(0.039)
	check(c.combo == 0, "buffer waits")
	c._step_melee(0.002)
	check(c.combo == 1 and is_equal_approx(c.lunge_velocity().length(), 2*26*2/0.25), "F follow-up has no B bonus")
	var follow: Dictionary = c.current_stage()
	check(is_equal_approx(follow.animationDuration * 2, original.combos[1].animationDuration), "return time")
	c._step_melee(follow.animationDuration + 0.001)
	check(not c.melee_active() and is_equal_approx(c.weapon_ready[a.slot],0.5) and is_equal_approx(c.plans[a.slot].cooldown,0.5), "recovery and cooldown")

	var ai = world.actors[1]
	prepare(ai, session.default_config("RX_78_3","kit_2"), 2, 5.0)
	var plan = ai.arsenal.plans[ai.slot]
	var authored: Dictionary = ai.model.weapons[ai.slot]
	check(plan.charge == authored.chargeSeconds and is_equal_approx(plan.charge_stage.chargeReleaseTime * 5, authored.meleeCharge.raiseSeconds), "charge duration independent of raise speed")
	check(is_equal_approx((plan.charged_release.animationDuration - plan.charge_stage.animationDuration) * 5, authored.meleeCharge.extraRecovery), "full charge recovery")
	ai.fired.connect(on_contact)
	ai.arsenal._begin_melee(ai.slot,authored.combos.size(),plan.charged_release.chargeReleaseTime)
	ai.arsenal.combo_age = plan.charged_release.hitStart - 0.001
	ai.arsenal._step_melee(0.03)
	ai.arsenal._step_melee(0.03)
	check(contacts == 1, "one contact when a single tick crosses the whole charged hit window")
	world.queue_free()
	await process_frame
	print("MELEE SPEED failures=",failures)
	quit(failures)
