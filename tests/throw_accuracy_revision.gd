extends SceneTree

var failed := 0
func check(ok: bool, label: String):
	if not ok:
		print("FAIL ", label)
		failed += 1

func _initialize():
	call_deferred("run")

func check_rod_cooldown(actor, config: Dictionary, ai_input: bool):
	var combat = load("res://scripts/ai/combat.gd")
	actor.configure(config)
	actor.set_deployment_pending(false)
	actor.entry_remaining = 0
	actor.facing = 0
	actor.order_aim = Vector2.RIGHT
	actor.order_target = actor.position + Vector2.RIGHT * 300
	var slot: int = actor.weapon_ids.find("ZN_MS_07B_HeatRod")
	var label: String = config.unit + (" AI" if ai_input else " player")
	check(slot in actor.model.main_slots, label+" heat rod equipped")
	if slot not in actor.model.main_slots: return
	var arsenal = actor.arsenal
	arsenal.switch_to(slot)
	arsenal.step(0.2)
	var launches := []
	var record := func(_source, _position, _direction, w):
		if w.id == "ZN_MS_07B_HeatRod": launches.append(w.id)
	actor.fired.connect(record)
	for tick in 560:
		if tick == 100:
			arsenal.switch_to(actor.model.main_slots[0])
			arsenal.switch_to(slot)
			check(arsenal.weapon_ready[slot] > 3.9, label+" switch retains cooldown")
		actor.order_fire = combat.wants_fire(actor, slot, true, 300) if ai_input else true
		arsenal.step(0.01)
		if tick == 0: check(is_equal_approx(arsenal.weapon_ready[slot], 5.0), label+" five second cooldown")
		if tick == 499:
			check(launches.size() == 1 and not arsenal.trigger(slot), label+" no early repeat")
	actor.order_fire = false
	actor.fired.disconnect(record)
	check(launches.size() == 2, label+" repeat after cooldown, launches="+str(launches.size()))

func run():
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.suspended = false
	world.ai_enabled = false
	var a = world.player
	var b = world.actors[1]
	var sys = world.projectile_system
	var net = load("res://scripts/network/online_battle.gd").new()
	net.world = world
	for other in world.actors:
		other.set_deployment_pending(true)
	for spec in [["MS_07B","","ZN_MS_07B_HeatRod",520], ["RX_78_2","main_2","EF_SHM",480]]:
		for case in ["straight","oblique","cross","short","miss","outside","handoff"]:
			var label: String = spec[2] + " " + case
			a.configure(session.default_config(spec[0],spec[1]))
			b.configure(session.default_config("RGM_79T"))
			for unit in [a,b]:
				unit.set_deployment_pending(false)
				unit.entry_remaining = 0
				unit.invulnerable = 0
				unit.velocity = Vector2.ZERO
				unit.facing = 0
				unit.visual.rotation = 0
			b.team = 1 - a.team
			a.position = Vector2(2000,1500)
			var yaw := 0.31 if case == "oblique" else 0.0
			var distance := 100 if case == "short" else 660 if case == "outside" else 440
			b.position = a.position + Vector2.from_angle(yaw) * distance
			a.order_target = b.position + (Vector2(0,115) if case == "miss" else Vector2.ZERO)
			a.order_aim = a.position.direction_to(a.order_target)
			var slot: int = a.weapon_ids.find(spec[2])
			check(slot >= 0,label+" equipped")
			if slot < 0: continue
			if spec[2] == "EF_SHM": a.slot = slot
			else: a.secondary_slot = slot
			a.visual.weapon_slot = a.slot
			a.visual.update_pose(0.01)
			a.arsenal.switch_remaining = 0
			a.arsenal.weapon_ready[slot] = 0
			sys.active.clear()
			sys.tethers.clear()
			if case == "cross": b.velocity = Vector2(0,245)
			world.spatial.rebuild(world.actors)
			var hp: float = b.hp
			check(a.arsenal.trigger(slot), label+" fired")
			for i in 75:
				a.arsenal.step(0.01)
				a.visual.update_pose(0.01)
				if not sys.active.is_empty(): break
			check(sys.active.size() == 1 and sys.tethers.size() == 1,label+" launch")
			if sys.active.is_empty(): continue
			if case == "handoff":
				sys.step(0.02)
				var before = sys.active[0]
				var snapshot = net.make_snapshot()
				var stored = snapshot.duplicate(true)
				sys.tethers.clear()
				net._restore_flights(snapshot,true)
				check(sys.active.size()==1 and sys.active[0]==before, label+" flight pooled")
				check(sys.tethers.size()==1 and is_same(sys.active[0].tether_flight,sys.tethers[0]),label+" attached")
				check(snapshot==stored,label+" checkpoint not mutated")
			var p = sys.active[0]
			check(is_equal_approx(p.remaining + p.age * p.speed, float(spec[3])), label+" actual range "+str(p.remaining))
			if case == "oblique" or case == "short":
				check(absf((b.position-p.start).cross(p.direction)) < 0.2, label+" release converges on reticle")
			for i in 34:
				b.position += b.velocity * 0.01
				world.spatial.rebuild(world.actors)
				sys.step(0.01)
			var hit: bool = case not in ["outside","miss"]
			check((b.hp < hp) == hit, label+" damage "+str(hp-b.hp))
			if hit:
				check(sys.tethers[0].limit < spec[3],label+" tip stopped at contact")
			print(label," hp lost=",hp-b.hp," length=",sys.tethers[0].limit)
	check_rod_cooldown(a, session.default_config("MS_07B"), false)
	check_rod_cooldown(b, session.default_config("MS_07B3"), true)
	net.free()
	world.queue_free()
	await process_frame
	print("THROWS failures=",failed)
	quit(int(failed != 0))
