extends SceneTree
## Clocks advance on physics ticks even when zero poses are drawn. Exercise
## the same managed submission used in a battle, without a refresh-rate timer.
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("TRAINING")
	session.room.merge({"team_size": 1, "enemies": 1, "training": true, "fog_of_war": false}, true)
	var w = load("res://scripts/battle_world.gd").new()
	root.add_child(w)
	w.set_physics_process(false)
	w.set_process(false)
	var a = w.actors[1]
	a.configure(session.default_config("RGM_79"))
	a.set_deployment_pending(false)
	a.entry_remaining = 0
	a.invulnerable = 0
	a.presentation_active = true
	a.visible = true
	a.visual.visible = true
	var v = a.visual
	var rig = v.timeline
	var seat = a.state_kernel
	v.reset_idle()
	v.clock = 0
	v.attack_clip = ""
	v.state_clip = ""
	a.order_move = Vector2.RIGHT
	a.order_aim = Vector2.RIGHT
	v.moving = true
	v.boosting = true
	a.velocity = Vector2.UP * 100.0
	a.facing = 0
	rig.advance(seat, 0.125, 160)
	check(is_equal_approx(v.clock, 0.125) and v.advanced_at_tick == 160, "physics clock is visible to the rig")
	check(is_equal_approx(v.idle_hold_until, 1.125), "movement postpones idle")
	check(is_equal_approx(absf(v.strafe_weight), 0.9375), "lateral lean integrates once")
	check(rig.submit(seat, 160, 160, 8, true), "initial pose")
	check(not rig.submit(seat, 160, 160, 8, true), "second draw same tick is free")
	rig.advance(seat, 0.125, 161)
	check(not rig.submit(seat, 161, 161, 8, true) and v.last_submit_tick == 161, "retain last sample within a window")
	check(v.clock == 0.25, "skipping the sample advances the clip normally")
	v.shield_visible = not v.shield_visible
	check(rig.submit(seat, 162, 162, 8, true), "shield edge bypasses the window")
	a.set_viewer_lock(true)
	check(rig.submit(seat, 163, 163, 8, true) and v.last_pose_window < 0, "lock forces full-rate sampling")
	a.set_viewer_lock(false)
	a.clash = {"test":true}
	rig.advance(seat, 0.125, 164)
	check(v.clock == 0.25, "a clash owns the clock")
	a.clash = {}
	v.attack_clip = "EnterPilot"
	v.attack_time = 0
	v.attack_rate = 1
	check(seat.boarding, "boarding is published to simulation")
	rig.advance(seat, 100.0, 165)
	check(v.attack_clip.is_empty() and not seat.boarding, "boarding ends on the same tick")
	v.attack_clip = "Common_Shoot_A"
	v.wrist_until = v.clock + 0.05
	rig.advance(seat, 0.0625, 166)
	check(v.attack_clip.is_empty() and v.wrist_until < 0, "wrist firing releases the hand")
	a.emergency_return_remaining = 2
	v.attack_clip = v.CROUCH
	v.attack_time = 0
	rig.advance(seat, 1.0, 167)
	check(v.attack_clip == v.CROUCH, "recall holds the crouch")
	a.emergency_return_remaining = -1
	rig.advance(seat, 1.0, 168)
	check(v.attack_clip.is_empty(), "recall cancellation releases the crouch")
	w.free()
	print("RIG CLOCK ", checks, " checks, ", failures, " failures")
	quit(1 if failures else 0)
