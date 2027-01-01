extends SceneTree
var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, label: String):
	if not ok:
		failures += 1
		print("FAIL: ",label)

func run():
	create_timer(35).timeout.connect(func(): quit(99))
	var controller = load("res://scripts/components/weapon_controller.gd")
	var muzzle_offset := Vector2(50,25)
	var mid_turn: float = controller.converged_bearing(Vector2.ZERO, muzzle_offset, Vector2(300,400), 0.0)
	check(is_equal_approx(mid_turn,Vector2(450,-25).angle()), "turn rate retained while aiming off axis")
	check(controller.converged_bearing(Vector2.ZERO, muzzle_offset, Vector2(20,0), 0.0)==0.0, "target before muzzle cannot reverse shot")
	check(controller.converged_bearing(Vector2.ZERO, muzzle_offset, Vector2(-300,0), 0.0)==0.0, "no tracking behind actor")
	check(is_equal_approx(controller.converged_bearing(Vector2.ZERO, muzzle_offset, Vector2(51,0), 0.0), deg_to_rad(-10.0)), "close shot correction bounded")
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
	var shots = world.projectile_system
	var point: Vector2 = world.camera.position
	for spec in [["RGM_79","machine_gun"],["RGM_79","beam_spray"],["RGM_79","bazooka"],["RX_79_G","machine_gun"],["RX_79_G","beam_rifle"]]:
		actor.configure(session.default_config(spec[0], spec[1]))
		actor.position = point
		var w: Dictionary = actor.weapon_data(actor.slot).duplicate(true)
		w.projectile.spreadAngle = 0.0
		var worst := 0.0
		for sample in [[0.0,300.0],[1.3,700.0],[-2.6,1200.0]]:
			actor.facing = sample[0]
			actor.visual.rotation = actor.facing
			actor.order_aim = Vector2.from_angle(actor.facing)
			actor.order_target = point + actor.order_aim * sample[1]
			var muzzle: Vector2 = actor.visual.muzzle_position(actor.slot, actor.arsenal.barrels[actor.slot])
			var count: int = shots.active.size()
			actor.arsenal._emit(actor.slot,w)
			check(shots.active.size()>count, w.id+" fires")
			if shots.active.size()==count: continue
			var shot = shots.active.back()
			check(shot.start.distance_to(muzzle)<0.01, w.id+" retains muzzle")
			var delta: Vector2 = actor.order_target - shot.start
			worst = maxf(worst,absf(delta.cross(shot.direction)))
			check(delta.dot(shot.direction)>0, w.id+" forward")
		print(spec," ",w.id," max perpendicular miss ",worst)
		check(worst<0.01, w.id+" converges on reticle")
	# Exercise both physical sides, a turret already tracking across the hull,
	# and launchers with no limb tags or an independent detonation range.
	actor.configure(session.default_config("RGM_79","machine_gun"))
	actor.position = point
	actor.facing = 0.0
	check(is_same(actor.turret_angles,actor.state_kernel.turret_angles),"live initial turret angles")
	actor.turret_angles = {"Port": PI / 2, "Starboard": -PI / 2}
	check(is_same(actor.turret_angles,actor.state_kernel.turret_angles),"network replacement rebinds turret angles")
	var weapon: Dictionary = actor.weapon_data(actor.slot).duplicate(true)
	weapon.requiredParts = []
	weapon.muzzle = {"mounts":[{"bone":"Port"},{"bone":"Starboard"}]}
	for barrel in [0,1]:
		var yaw: float = PI / 2 if barrel == 0 else -PI / 2
		var axis := Vector2.from_angle(yaw)
		var offset := Vector2(50,30 if barrel==0 else -30).rotated(yaw)
		actor.order_target = point + axis * 700
		var angle: float = actor.arsenal.launch_bearing(point+offset,weapon,barrel)
		check(absf((actor.order_target-point-offset).cross(Vector2.from_angle(angle)))<0.01,"independent turret "+str(barrel))
		actor.order_target = point + axis * 51
		angle = actor.arsenal.launch_bearing(point+offset,weapon,barrel)
		check(is_equal_approx(angle-yaw,deg_to_rad(-10.0 if barrel==0 else 10.0)),"opposite 10 degree limits")
	actor.turret_angles.clear()
	actor.order_target = point + Vector2(0,500)
	weapon.muzzle = {"bone":"Body"}
	weapon.projectile.spreadAngle = 0.0
	var origin := point + Vector2(50,-35)
	for mode in ["trackingSeconds","groundTarget","explodeAtTarget","tether"]:
		var special := weapon.duplicate(true)
		special.projectile[mode] = 1 if mode!="tether" else {}
		actor.order_target = point + Vector2(300,400)
		var angle: float = actor.arsenal.launch_bearing(origin,special,0)
		check(is_equal_approx(angle,Vector2(450,35).angle()),mode+" corrects relative to barrel")
		shots.fire(actor,origin,Vector2.from_angle(angle),special)
		var shot = shots.active.back()
		check(absf(shot.direction.angle()-angle)<0.0001,mode+" keeps launch direction")
		if mode=="groundTarget":
			check(shot.destination.is_equal_approx(origin+shot.direction*origin.distance_to(actor.order_target)),"shell fuse range")
	shots.tethers.clear()
	actor.configure(session.default_config("RTX_440"))
	actor.position = point
	actor.visual.rotation = 0.0
	actor.facing = 0.0
	actor.order_target = point + Vector2(450,0)
	var spray_checked := false
	for slot in actor.weapon_ids.size():
		var spray: Dictionary = actor.weapon_data(slot).duplicate(true)
		if not spray.has("flame"): continue
		spray.runtime_slot = slot
		var nozzle: Vector2 = actor.visual.muzzle_position(slot,0)
		shots.fire(actor,nozzle,Vector2.RIGHT,spray)
		shots._step_flames(0.01)
		var stream = shots.flames.back()
		check(absf((actor.order_target-stream.position).cross(stream.direction))<0.01,"sustained flame follows nozzle")
		shots.flames.clear()
		spray_checked = true
		break
	check(spray_checked,"flamethrower fixture")
	var mounts := 0
	var paired := 0
	for unit in ["RX_77_2","WhiteBase","RTX_440","RX_75","MS_06K","MSM_07","MS_07B","RGM_79"]:
		actor.configure(session.default_config(unit))
		actor.position = point
		actor.facing = 0.0
		actor.visual.rotation = 0.0
		actor.order_target = point+Vector2(1500,0)
		for slot in actor.weapon_ids.size():
			var w: Dictionary = actor.weapon_data(slot)
			if not w.has("projectile") and not w.has("flame"): continue
			if w.get("disabled",false) or w.get("type")=="melee": continue
			if actor.arsenal.Launcher.independent_landing(w): continue
			var count: int = maxi(1,w.get("muzzle",{}).get("mounts",[]).size())
			if count>1: paired+=1
			for barrel in count:
				var muzzle: Vector2 = actor.visual.muzzle_position(slot,barrel)
				var bearing: float = actor.arsenal.launch_bearing(muzzle,w,barrel)
				var expected := clampf(muzzle.angle_to_point(actor.order_target),deg_to_rad(-10.0),deg_to_rad(10.0))
				check(is_equal_approx(bearing,expected),unit+" "+w.id+" barrel "+str(barrel))
				mounts+=1
	check(mounts>10 and paired>0,"real world multi-barrel fixtures")
	print("Tested ",mounts," mounts including ",paired," multi-barrel weapons")
	world.queue_free()
	await process_frame
	print("WEAPON CONVERGENCE failures=",failures)
	quit(1 if failures else 0)
