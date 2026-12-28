extends SceneTree

const GUNS = {"ZN_MS_14JG_BMG":14, "ZN_MS_14FS_BMG":17}
var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, msg: String):
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ",msg)

func run():
	var session = root.get_node("Session")
	var catalog = root.get_node("Catalog")
	preload("res://scripts/training/training_session.gd").prepare()
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	var actor = world.player
	for id in ["MS_14JG","MS_14JG_MsgCustom","MS_14FS"]:
		var entry = catalog.index[id]
		for kit in entry.kits:
			actor.configure(session.default_config(id,kit.id))
			actor.set_deployment_pending(false)
			actor.entry_remaining = 0
			var slot = actor.model.main_slots[1]
			actor.slot = slot
			var gun = actor.weapon_data(slot)
			var label = "%s %s %s WIP=%s" % [id, entry.name, kit.name, entry.get("wip",false)]
			if not GUNS.has(gun.id):
				check(id=="MS_14FS" and kit.id!="kit_3",label+" alternate kit")
				continue
			var arsenal = actor.arsenal
			var initial = arsenal.reserve_capacity(slot)
			var per_cycle = GUNS[gun.id]
			check(initial==per_cycle*5,label+" "+gun.id+" reserve="+str(initial))
			var cycles := []
			var previous = initial
			var tick := 1.0 / Engine.physics_ticks_per_second
			for frame in 80*Engine.physics_ticks_per_second:
				# Hold auto or re-trigger a burst as soon as it becomes ready.
				actor.order_fire = gun.fireMode=="auto" or (arsenal.weapon_ready[slot]<=0 and not arsenal.primary_held)
				arsenal.step(tick)
				if arsenal.locked[slot]:
					cycles.append(previous-arsenal.reserves[slot])
					previous = arsenal.reserves[slot]
					actor.order_fire = false
					for cooldown in 48:
						if not arsenal.locked[slot]: break
						arsenal.step(0.25)
				if arsenal.reserves[slot]<=0: break
			actor.order_fire = false
			check(cycles==[per_cycle,per_cycle,per_cycle,per_cycle,per_cycle] and arsenal.reserves[slot]==0,label+" live overheat cycles "+str(cycles))
			arsenal.resupply(6.0)
			check(arsenal.reserves[slot]==initial,"resupply cap")
			world.projectiles.clear()
	world.queue_free()
	await process_frame
	print("BEAM MG failures=",failures)
	quit(failures)
