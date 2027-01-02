extends SceneTree

var failures := 0
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func run() -> void:
	var controller = load("res://scripts/components/weapon_controller.gd")
	var spec := {"tuning":{"windup":0.25,"interval":0.1,"returnTime":0.5,"reload":2.5,"speed":1000},
		"burst":{"count":3,"interval":0.125},"burstRecovery":0.25,"chargeSeconds":1.25}
	var baseline = controller.SlotPlan.new(spec, 0)
	check(baseline.shooting_speed == 1 and baseline.cooldown == 0.75, "default cadence and burst lockout")
	for pair in [[0,0.1],[0.5,0.5],[2,2],[9,5]]:
		spec.shootingSpeed = pair[0]
		var plan = controller.SlotPlan.new(spec, 0)
		check(plan.shooting_speed == pair[1] and plan.offsets[0] == 0.25 / pair[1], "clamped windup %s" % pair[0])
		check(is_equal_approx(plan.offsets[2] - plan.offsets[0],0.25) and plan.cooldown == baseline.cooldown, "burst spacing and cooldown")
		check(plan.charge == 1.25 and plan.reload_time == 2.5 and spec.tuning.speed == 1000, "charge, reload and velocity")
	spec.shootingSpeed = 2
	spec.burst.schedule = [{"time":0.1},{"time":0.25},{"time":0.6}]
	var custom = controller.SlotPlan.new(spec,0)
	check(is_equal_approx(custom.offsets[0],0.225) and is_equal_approx(custom.offsets[2],0.725),"scheduled rounds shift together")
	var mortar = controller.SlotPlan.new(spec.merged({"mortar":spec.burst}),0)
	check(mortar.offsets[0] == 0 and is_equal_approx(mortar.offsets[2],0.5),"mortar skips lead-in")
	var ray = controller.SlotPlan.new(spec.merged({"irradiation":{"short":true,"duration":0.75,"warningSeconds":0.5}}),0)
	check(ray.offsets[0] == 0.125 and ray.cooldown == 1.5,"short beam timing")
	check(spec.tuning.windup == 0.25 and spec.tuning.returnTime == 0.5, "catalog timing is unmodified")

	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("TRAINING")
	session.room.team_size = 1
	session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	var a = world.player
	a.configure(session.default_config("RGM_79"))
	a.model = a.model.duplicate(true)
	var gun: Dictionary = a.weapon_data(1).duplicate(true)
	gun.merge({"shootingSpeed":2.0,"clip":"Common_Shoot_A","fireMode":"semi","burst":{"count":1},
		"chargeSeconds":0,"lockSeconds":0,"combos":[]},true)
	gun.tuning.merge({"interval":1.0,"windup":0.25,"returnTime":0.25},true)
	var sidearm := gun.duplicate(true)
	sidearm.shootingSpeed = 0.5
	sidearm.symmetricWrist = true
	a.model.weapons = [gun,sidearm]
	a.model.main_slots = [0]
	a.model.secondary_slots = [1]
	a.weapon_ids = [gun.id,sidearm.id]
	a.slot = 0
	a.secondary_slot = 1
	var arsenal = a.arsenal
	arsenal.reset()
	check(arsenal.trigger(0) and a.visual.attack_rate == 2.0,"native trigger sets attack rate")
	check(arsenal.weapon_ready[0] == 1 and arsenal.first_pending().get("remaining") == 0.125,"real trigger delay")
	a.visual.update_pose(0.0625,false)
	check(a.visual.attack_time == 0.125,"clip advances in source seconds")
	arsenal.clear_pending()
	check(arsenal.trigger(1) and arsenal.first_pending().get("remaining") == 0.5,"secondary windup")
	check(is_equal_approx(a.visual.wrist_until - a.visual.clock, 0.8),"wrist hold and return match playback")
	a.visual.play_attack("Common_Shoot_A")
	check(a.visual.attack_rate == 1.0, "next action does not inherit shooting speed")
	print("shooting speed checks=",checks," failures=",failures)
	world.queue_free()
	quit(1 if failures else 0)
