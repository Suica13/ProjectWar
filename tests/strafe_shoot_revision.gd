extends SceneTree
var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, title: String):
	print("PASS: " if ok else "FAIL: ", title)
	if not ok: failures += 1
func run():
	var session = root.get_node("Session")
	session.reset_formation(); session.create_room(); session.room.team_size = 1; session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new(); root.add_child(world)
	world.set_physics_process(false); world.ai_enabled = false
	var actor = world.player
	actor.configure(session.default_config("RGM_79"))
	var visual = actor.visual
	actor.facing = 0; actor.motor.boost_age = 1
	actor.stun_remaining = 0; visual.dead = false; visual.state_clip = ""
	visual.moving = true; visual.boosting = true
	actor.arsenal.jobs.clear()
	check(not actor.arsenal.attacking(), "ordinary shot has no pending attack job")
	var lower := ["Pelvis", "LeftLeg", "RightLeg", "LeftFoot", "RightFoot"]
	for side in ["left", "right"]:
		actor.velocity = Vector2.RIGHT.orthogonal() * (-300 if side == "left" else 300)
		visual.play_attack("Common_Shoot_A")
		visual.update_pose(0.1, false)
		var shot: Dictionary = visual.pose_for("Common_Shoot_A", visual.attack_time, false)
		var preserved := true
		for bone in shot:
			if not bone in lower and visual.current_pose.get(bone, {}) != shot[bone]: preserved = false
		check(preserved, side + " boost preserves firing upper body")
		var native: Dictionary = actor.model.unit.godotMotion[side]
		var legs_match := true
		for bone in lower:
			if native.has(bone):
				for field in ["x", "y", "dir", "height"]:
					if not is_equal_approx(float(visual.current_pose.get(bone, {}).get(field, 0)), float(native[bone].get(field, 0))): legs_match = false
		check(legs_match, side + " boost keeps directional lower body")
		visual.update_pose(2, false)
		check(visual.attack_clip.is_empty(), side + " shooting animation finishes")
		var restored := true
		for bone in native:
			if not native[bone] is Dictionary: continue
			for field in ["x", "y", "dir", "height"]:
				if not is_equal_approx(float(visual.current_pose.get(bone, {}).get(field, 0)), float(native[bone].get(field, 0))): restored = false
		check(restored, side + " full boost pose resumes after shooting")
	world.queue_free(); await process_frame; await process_frame
	print("STRAFE SHOOT failures=", failures); quit(failures)
