extends SceneTree
## The presentation budget never owns animation time, motor state, or weapon contacts.
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, reason: String) -> void:
	checks += 1
	if ok: return
	if failures < 8: push_error(reason)
	failures += 1

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("TRAINING")
	session.room.team_size = 2
	session.room.enemies = 2
	var battle = load("res://scripts/battle_world.gd").new()
	root.add_child(battle)
	battle.set_physics_process(false)
	battle.ai_enabled = false
	var a = battle.actors[1]
	a.configure(session.default_config("RGM_79"))
	a.set_deployment_pending(false)
	a.entry_remaining = 0
	a.position = Vector2(3000, 2000)
	a.invulnerable = 0.0
	a.is_player = false
	battle.camera.position = a.position + Vector2(1200, 0)
	battle.camera.zoom = Vector2.ONE * 0.28
	var display = a.visual
	var previous := 0
	for count in [36, 100, 200, 300, 500, 1000]:
		battle.presented_count = count
		var stride: int = display._display_stride(battle)
		check(stride >= previous and stride <= 8, "distance bands %d" % count)
		previous = stride
	check(previous == 8, "1000 units at tactical zoom")
	a.presentation_active = true
	a.visible = true
	display.visible = true
	battle._update_rig_budget(1)
	check(battle.rig_bands.size() == battle.actors.size(), "real roster ranked")
	battle.rig_bands[a.actor_id] = 2
	check(display._display_stride(battle) == 10, "distant rig tier")
	battle.rig_bands[a.actor_id] = 1
	check(display._display_stride(battle) == 8, "priority rig tier")
	battle.camera.zoom = Vector2.ONE
	battle._update_rig_budget(2)
	check(battle.rig_bands.is_empty(), "zoom restores normal sampling")
	battle.camera.zoom = Vector2.ONE * 0.28
	check(not display.sensor_leds.is_empty(), "lens fixture")
	display.last_submit_tick = -1
	display._process(0.0)
	for led in display.sensor_leds.values(): check(led.z_index == 1, "dense LED layer")
	a.set_viewer_lock(true)
	display.last_submit_tick = -1
	display._process(0.0)
	for led in display.sensor_leds.values(): check(led.z_index == 0, "locked LED restored")
	a.set_viewer_lock(false)
	battle.advance_pose_phase(33)
	battle.advance_pose_phase(41)
	check(battle.pose_phase == 36, "catch-up retains a staggered presentation budget")
	battle.advance_pose_phase(41)
	check(battle.pose_phase == 36, "no extra simulation or pose work between ticks")
	battle.advance_pose_phase(42)
	check(battle.pose_phase == 37, "normal presentation cadence")
	battle.presented_count = 20
	battle.advance_pose_phase(50)
	check(battle.pose_phase == 50, "ordinary matches keep the physics cadence")
	battle.presented_count = 1000
	battle._last_draw_tick = -1
	a.read_steering({"move":Vector2(4,0), "aim":Vector2(0,2)})
	check(a.order_target == a.position + Vector2.DOWN * 1000 and a.order_move == Vector2.RIGHT, "steering defaults")
	a.read_actions({"fire":true,"secondary":true,"zoom":1.2})
	check(a.input_prevents_idle(a.order_aim, a.order_target), "held firing suppresses idle")
	a.read_actions({})
	a.read_steering({})
	check(not a.input_prevents_idle(a.order_aim,a.order_target), "neutral input returns idle")
	check(a.input_prevents_idle(a.order_aim,a.order_target+Vector2.RIGHT), "target motion suppresses idle")
	var shadows = load("res://scripts/components/unit_shadows.gd").new()
	shadows.world = battle
	shadows._begin_footprints()
	check(shadows.footprints.instance_count >= battle.actors.size(), "reserve shadow batch")
	shadows.paint_actor(a, false)
	check(shadows.used == 1 and shadows.rows[0] == 1 and shadows.rows[5] == 1, "ground shadow recorded")
	var origin: Vector2 = a.position + Vector2(a.visual.position.x,0) + battle.city.shadow_direction * (12.0 + maxf(0,a.elevation)*0.45)
	check(origin.is_equal_approx(Vector2(shadows.rows[3],shadows.rows[7])), "footprint orientation")
	shadows.free()
	a.is_player = true
	check(display._display_stride(battle) == 1, "local player")
	a.is_player = false
	battle.camera_target = a
	check(display._display_stride(battle) == 1, "spectator")
	battle.camera_target = null
	a.set_viewer_lock(true)
	check(display._display_stride(battle) == 1, "locked target")
	a.set_viewer_lock(false)
	a.arsenal.combo = 0
	check(display._display_stride(battle) == 1, "close combat")
	a.arsenal.combo = -1
	a.abilities.evasion = 0.4
	check(display._display_stride(battle) == 1, "evasion")
	a.abilities.evasion = 0.0
	display.distant_pose_interval = 0
	check(display._display_stride(battle) == 1, "forced full rate")
	display.distant_pose_interval = 1.0 / 30.0
	battle.camera.position = a.position
	battle.camera.zoom = Vector2.ONE
	check(display._display_stride(battle) == 1, "near view")
	a.presentation_active = false
	display.last_pose_window = 123
	a.presentation_active = true
	check(display.last_pose_window == -1, "re-entry refresh")

	# A held frame must keep its barrel with the rest of the rig. A full-rate
	# frame must sync the barrel before the same-tick shell and flash events.
	a.configure(session.default_config("RX_77_2","kit_2"))
	var gun_slot:int = a.weapon_ids.find("Common_DoubleCannon")
	check(gun_slot >= 0, "Guncannon twin shoulder mount")
	if gun_slot >= 0:
		var barrel:Sprite2D = display.sprites.RX_77_2_Cannon
		var current:Vector2 = display.muzzle_position(gun_slot, 0)
		var held := barrel.transform
		held.origin += Vector2(3, 5)
		barrel.transform = held
		display.last_pose_window = 3
		var query_point:Vector2 = display.muzzle_position(gun_slot, 0)
		check(barrel.transform == held and current.is_equal_approx(query_point), "held barrel stays with rig, contact stays current")
		display.last_pose_window = -1
		display.compiled.RX_77_2_Cannon.last_x = INF
		var tip:Vector2 = display.muzzle_position(gun_slot, 0)
		check(barrel.to_global(Vector2(6,-14)).is_equal_approx(tip - Vector2.DOWN*a.elevation), "full-rate muzzle and barrel agree")

	# Compare exact local transforms against the existing sprite path, including
	# invisible layers and the frame where a weapon is changing hands.
	var samples := 0
	for unit in ["RGM_79","MS_06F","RX_78_3","RGM_79_Commander"]:
		a.configure(session.default_config(unit))
		display.moving = true
		display.weapon_slot = a.slot
		display.play_attack(str(a.weapon_data().get("clip","")))
		for i in 32:
			display.advance_animation(1.0 / 60)
			display.update_pose(0.0, false)
			for layer in display.render_layers:
				var binding = display.compiled[layer.name]
				if binding.mounted or display.battle_rig == null: continue
				var sprite: Sprite2D = binding.sprite
				var original := sprite.transform
				var query: Transform2D = display.contact_layer(layer, sprite)
				check(original == sprite.transform, "contact must not update the displayed rig")
				display.apply_layer_transform(layer, sprite)
				check(query.is_equal_approx(sprite.transform), "%s/%s transform" % [unit, layer.name])
				samples += 1
	check(samples > 500, "no rig samples")
	# Force FIFO eviction and compare shared mixed frames to unshared solves.
	var rig = display.battle_rig
	var mixtures := 0
	for i in 520:
		display.pose_for("OnMovingWalk", i / 60.0)
		if display.last_sample == null: continue
		var lower = display._baked(display.last_sample)
		display.pose_for("Common_Idle", floori(i / 23.0) / 60.0)
		if display.last_sample == null: continue
		var upper = display._baked(display.last_sample)
		var frame = rig.moving_attack(upper,lower)
		if frame == null: continue
		check(frame == rig.moving_attack(upper,lower), "mixed frame reused")
		var ref_frame = rig.combine_legs(frame.pose,upper,lower)
		check(frame.values == ref_frame.values, "mixed frame values")
		mixtures += 1
	check(mixtures > rig.MIX_LIMIT, "mixed cache pressure")
	check(rig._mix_fifo.size() <= 2 * rig.MIX_LIMIT, "cache bound")
	print("CROWD DISPLAY checks=", checks, " layers=",samples," pairs=",mixtures," failures=",failures)
	battle.free()
	quit(int(failures > 0))
