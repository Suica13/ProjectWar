extends SceneTree

# Standalone, deterministic comparison covering the original public state and
# the same snapshot replacement / in-place updates used by real controllers.
var failures := 0
var checks := 0
var events: Array = []
var shots: Array = []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func reset(a) -> void:
	a.order_fire = false
	a.order_secondary = false
	a.slot = 0
	a.secondary_slot = 1
	a.stun_remaining = 0.0
	a.guarding = false
	a.arsenal.reset()
	shots.clear()
	events.clear()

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
	var a = world.player
	a.configure(session.default_config("RGM_79"))
	a.model = a.model.duplicate(true)
	var gun: Dictionary = a.weapon_data(1).duplicate(true)
	gun.merge({"template":"test_burst","ammoCapacity":3,"heat":null,"combos":[],
		"chargeSeconds":0,"lockSeconds":0,"fireMode":"burst","reserveAmmo":6,
		"burst":{"count":3,"interval":0.125,"schedule":[{"time":0},{"time":0.25},{"time":0.5}]}},true)
	gun.tuning.merge({"windup":0.125,"reload":0.5,"interval":1.0},true)
	var beam := gun.duplicate(true)
	beam.heat = {"perShot":60.0,"recovery":10.0,"overheatRecovery":20.0}
	beam.burst = {"count":1}
	beam.chargeSeconds = 0.25
	beam.fireMode = "charge"
	a.model.weapons = [gun,beam,gun,gun]
	a.model.main_slots = [0,2]
	a.model.secondary_slots = [1]
	a.weapon_ids = [gun.id,beam.id,gun.id,gun.id]
	for c in a.fired.get_connections(): a.fired.disconnect(c.callable)
	for c in a.feedback.get_connections(): a.feedback.disconnect(c.callable)
	a.feedback.connect(func(_unit,name,data): events.append([name,data.get("slot",-1)]))
	a.fired.connect(func(_unit,_origin,_dir,data): shots.append(int(data.runtime_slot)))
	var w = a.arsenal
	reset(a)
	check(w.trigger(0) and w.jobs.size() == 3, "schedule created")
	check(w.weapon_ready[0] == 1 and w.jobs[1].remaining == 0.375, "custom schedule with windup")
	for tick in 5:
		w.step(0.125)
		check(shots.size() == 1 + (tick >> 1), "scheduled shot %d" % tick)
	check(a.ammo[0] == 0 and w.reloads[0] == 0.5 and a.burst_left == 0, "automatic reload after last shot")
	check(events.count(["reloadStart",0]) == 1, "reload notification once")
	w.step(0.5)
	check(a.ammo[0] == 3 and w.reserves[0] == 3 and a.cooldown == 0 and a.reload_remaining == 0, "HUD and inventory after reload")
	check(events.count(["reloadEnd",0]) == 1, "reload end once")
	w.trigger(0)
	check(w.jobs[0].remaining == 0.125 and w.jobs[0].payload.id == gun.id, "recycled jobs have fresh payload and timing")
	a.stun_remaining = 1.0
	w.step(0.125)
	check(w.jobs.is_empty() and shots.size() == 3, "stun cancels without firing")
	reset(a)
	w.step(0.125)
	# Replace all arrays, as in server handover and local owner correction.
	a.ammo = [0,0,1,0]
	w.reserves = [2,4,1,2]
	w.weapon_ready = [0.25,0.0,0.125,0.5]
	w.reloads = [0.125,0.0,0.125,0.125]
	w.heats = [0.0,10.0,0.0,0.0]
	w.locked = [false,true,false,false]
	w.empty_notified.fill(true)
	w.step(0.125)
	check(a.ammo == [2,0,2,0] and w.reserves == [0,4,0,2], "simultaneous partial reloads")
	check(events == [["reloadEnd",0],["reloadEnd",2]], "per-slot event order")
	check(w.heats[1] == 7.5 and w.locked[1] and w.weapon_ready == [0.125,0.0,0.0,0.5], "replacement arrays and inactive slot")
	w.activate_slot(3)
	w.activate_slot(3)
	w.step(0.375)
	check(w.heats[1] == 0 and not w.locked[1] and a.ammo[3] == 2 and w.weapon_ready[3] == 0.125, "activate hidden slot exactly once")
	w.heats[1] = 10.0
	w.step(0.25)
	check(w.heats[1] == 7.5, "in-place normal heat recovery")
	w.reserves[2] = 2
	a.ammo[2] = 0
	a.clash = {"active":true}
	w.step(1)
	check(w.heats[1] == 7.5 and w.reloads[2] == 0, "clash freezes all timers")
	a.clash.clear()
	w.step(0.125)
	check(w.reloads[2] == 0.5, "in-place empty magazine detected")
	reset(a)
	a.order_secondary = true
	w.step(0.125)
	w.step(0.125)
	check(w.secondary_charge_slot == 1 and w.secondary_charge == 0.25, "secondary charge clock")
	check(events == [["chargeStart",1],["chargeReady",1]], "charge notifications once")
	a.order_secondary = false
	w.step(0.125)
	check(w.secondary_charge_slot == -1 and w.jobs.size() == 1, "release enqueues charged round")
	w.step(0.125)
	check(shots == [1] and w.reserves[1] == 5 and w.reloads[1] == 0, "heat weapon uses reserve")
	reset(a)
	a.slot = 1
	a.secondary_slot = -1
	a.order_fire = true
	w.step(0.25)
	check(w.charge == 0.25 and w.charge_slot == 1, "primary charge")
	w.switch_to(0)
	check(w.charge_slot < 0 and w.charge == 0, "switch interrupts charge")
	gun.burst = {"count":1}
	gun.tuning.reload = 1.5
	reset(a)
	check(w.trigger(0) and w.jobs.size() == 1, "reset refreshes fire plan")
	w.jobs.clear()
	a.ammo[0] = 0
	w.step(0.125)
	check(w.reloads[0] == 1.5, "reset refreshes reload duration")
	print("WEAPON STATE checks=",checks," failures=",failures)
	world.queue_free()
	await process_frame
	await process_frame
	quit(1 if failures else 0)
