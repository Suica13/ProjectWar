extends SceneTree
## Compare the live firing clock against a full pose at the very same time.
## No draw or frame advance occurs between queries, even at clip boundaries.
var checked := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checked += 1
	if ok: return
	if failures < 6: push_error(message)
	failures += 1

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
	world.ai_enabled = false
	var a = world.actors[1]
	var v = a.visual
	var fast := 0
	for unit in ["RGM_79", "MS_06F", "MS_09", "RX_77_2", "Type61A5", "MTank"]:
		var config = session.default_config(unit, "kit_2") if unit == "RX_77_2" else session.default_config(unit)
		a.configure(config)
		a.set_deployment_pending(false)
		a.entry_remaining = 0.0
		a.position = Vector2(3100, 2500)
		a.is_player = false
		a.order_scoped = false
		a.arsenal.switch_remaining = 0.0
		a.stun_remaining = 0.0
		v.guarding = false
		v.state_clip = ""
		v.last_pose_window = -1
		var slot: int = a.weapon_ids.find("Common_DoubleCannon") if unit == "RX_77_2" else a.slot
		if slot < 0 or v.battle_rig == null:
			check(false, "missing fixture " + unit)
			continue
		var clip := str(a.weapon_data(slot).get("clip", "Common_Shoot_A"))
		if clip.is_empty(): clip = "Common_Shoot_A"
		var duration := float(a.model.animations.get(clip, {}).get("duration", 0.5))
		var mounts: Array = a.model.unit.get("vehicleController", {}).get("turrets", [])
		if unit == "Type61A5": check(mounts.size() == 2, "independent gun and MG bearings")
		if unit == "MTank": check(mounts.is_empty(), "fixed gun fixture")
		var initial_fast := fast
		for frame in 40:
			for i in mounts.size():
				a.turret_angles[mounts[i].bone] = sin(frame * 0.37 + i) * PI
			var label: String = unit + "/" + str(frame)
			v.clock = frame * 0.171
			v.rotation = frame * 0.21
			a.elevation = 5.0 if frame % 7 == 0 else 1.0
			a.velocity = Vector2(-110, 0) if frame % 2 == 0 else Vector2(95, 0)
			v.moving = frame % 4 != 0
			v.boosting = frame % 3 == 1
			v.strafe_weight = 0.0
			v.play_attack(clip if frame % 6 != 0 else "")
			v.attack_time = duration * (frame % 11) / 10.0
			a.viewer_locked = false
			var before: int = v.timeline.socket_samples
			var fast_origin: Vector2 = v.muzzle_position(slot, frame % 2)
			fast += int(v.timeline.socket_samples) - before
			v.ensure_rig_pose()
			var channels: PackedFloat64Array = v.battle_frame.values
			var hold: float = v.idle_hold_until
			a.viewer_locked = true
			var full_origin: Vector2 = v.muzzle_position(slot, frame % 2)
			v.ensure_rig_pose()
			check(channels == v.battle_frame.values, label + " current bone sample")
			check(fast_origin == full_origin and hold == v.idle_hold_until, label + " world-space barrel and idle deadline")
		a.viewer_locked = false
		if not mounts.is_empty():
			check(fast > initial_fast, unit + " sampled live turret bearings")
		var fallback_before: int = v.timeline.socket_samples
		a.arsenal.reloads[a.slot] = 0.3
		v.muzzle_position(slot)
		a.arsenal.reloads[a.slot] = 0.0
		v.guarding = true
		v.muzzle_position(slot)
		v.guarding = false
		check(v.timeline.socket_samples == fallback_before, unit + " complex poses use full path")
	check(fast > 60, "ordinary firing must actually use the socket path")
	print("MUZZLE CLOCK checks=", checked, " fast=", fast, " failures=", failures)
	world.queue_free()
	await process_frame
	quit(1 if failures else 0)
