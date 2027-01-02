extends SceneTree

# Exercise the actual equipped slot, not just the library template. Imported
# units and editor-saved kits may both carry their own muzzle/clip overrides.
const LAUNCHERS = {
	"FA_78_1":["EF_FA_78_1_MS"],
	"FA_78_G":["EF_FA_78_G_MS"],
	"FA_78_1B":["EF_FA_78_1B_MS","EF_FA_78_1B_MoveShoot"],
	"FA_78_3":["EF_FA_78_3_MS"],
	"HFA_78_3_SUPPLY":["EF_HFA_78_3_BodyMS"]
}
var failures := 0
var rounds := []
var tested := {}

func check(ok, message):
	if not ok:
		failures += 1
		push_error(message)

func _initialize():
	call_deferred("run")

func run():
	var session = root.get_node("Session")
	preload("res://scripts/training/training_session.gd").prepare()
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate()
	root.add_child(screen)
	screen.set_physics_process(false)
	screen.set_process(false)
	var world = screen.world
	world.set_physics_process(false)
	world.ai_enabled = false
	world.suspended = false
	var actor = world.player
	for connection in actor.fired.get_connections():
		actor.fired.disconnect(connection.callable)
	actor.fired.connect(func(_a,pos,_dir,_w): rounds.append(pos))
	for e in root.get_node("Catalog").entries:
		if not LAUNCHERS.has(e.id) and e.id not in ["MS_06K","RGC_80","RX_81AS","RX_77_2","RTX_440"]: continue
		for kit in e.kits:
			screen.training_panel.switch_player(session.default_config(e.id,kit.id))
			for i in actor.model.main_slots + actor.model.secondary_slots:
				var gun = actor.weapon_data(i)
				if gun.id in LAUNCHERS.get(e.id,[]):
					check_slot(actor, i, gun, true)
				elif gun.id.begins_with("Common_Cannon") or gun.id.begins_with("Common_DoubleCannon"):
					check_slot(actor, i, gun, false)
				elif gun.id == "EF_FA_78_1B_LMS":
					check(gun.muzzle.mounts.size()==1 and gun.muzzle.mounts[0].offset.y<0,"backpack LMS keeps its own mount")
	for list in LAUNCHERS.values():
		for id in list: check(tested.has(id),id+" not equipped")
	check(tested.has("Common_Cannon"),"missing single cannon")
	check(tested.has("Common_DoubleCannon"),"missing double cannon")
	print("Mobile cannons + FA launchers ",tested," failures=",failures)
	screen.queue_free()
	await process_frame
	quit(1 if failures else 0)

func check_slot(actor, slot, gun, missile):
	var label = actor.model.unit.id+"/"+actor.model.kit+"/"+gun.id
	actor.arsenal.reset()
	actor.entry_remaining=0
	actor.set_deployment_pending(false)
	actor.facing=0
	actor.velocity=Vector2.RIGHT*100
	actor.order_aim=Vector2.RIGHT
	actor.order_target=actor.position+Vector2.RIGHT*1200
	if slot in actor.model.main_slots:
		actor.slot=int(slot)
		actor.visual.weapon_slot=int(slot)
	else:
		actor.secondary_slot=int(slot)
	actor.visual.pose_valid=false
	actor.visual.update_pose(0.02)
	rounds.clear()
	if missile:
		var mounts=gun.muzzle.mounts
		check(mounts.size()==4,label+" four ports")
		for mount in mounts:
			check(mount.bone=="Body" and mount.offset.y>0,label+" chest attachment")
		for i in gun.volley.schedule.size():
			check(int(gun.volley.schedule[i].barrel)==i%4,label+" launch schedule")
	else:
		check(gun.get("stopToFireDuration",0)==0,label+" movement allowed")
	check(actor.arsenal.trigger(slot),label+" firing on the move")
	actor.arsenal.step(float(gun.tuning.get("windup",0))+0.025)
	if missile:
		# The B variant fires two per pull. Let the normal cooldown expire
		# so the second pull must carry on from the third physical tube.
		var second_pull := false
		for i in 180:
			if rounds.size()>=4: break
			actor.arsenal.step(0.05)
			if not second_pull and rounds.size()==2 and gun.volley.count==2 and actor.arsenal.weapon_ready[slot]<=0:
				second_pull=actor.arsenal.trigger(slot)
		check(rounds.size()>=4,label+" missiles emitted")
		for i in mini(4,rounds.size()):
			check(rounds[i].is_equal_approx(actor.visual.muzzle_position(slot,i)),label+" origin "+str(i))
			for j in i: check(not rounds[j].is_equal_approx(rounds[i]),label+" repeated port "+str(i))
	else:
		check(not actor.arsenal.channeling() and not rounds.is_empty(),label+" no firing stop")
	tested[gun.id]=tested.get(gun.id,0)+1
