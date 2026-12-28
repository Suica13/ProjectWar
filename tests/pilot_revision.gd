extends SceneTree
var failures := 0

func _initialize(): call_deferred("run")

func check(ok: bool, reason: String):
	print("PASS " if ok else "FAIL ", reason)
	if not ok: failures += 1

func run():
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	# This fixture ticks actors manually, so no world visibility pass runs.
	session.room.fog_of_war = false
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	var driver = world.player
	driver.configure(session.default_config("RGM_79"))
	var enemy = world.actors[1]
	# Pick an open lane long enough for both the exit and a second walk.
	# The random spawn can face a wall just beyond the hatch path.
	var grid = world.city.grid
	for x in range(4, grid.region.size.x - 3):
		var cell = Vector2i(x,10)
		if not grid.is_point_solid(cell) and not grid.is_point_solid(cell+Vector2i.RIGHT) and not grid.is_point_solid(cell+Vector2i.RIGHT*2):
			driver.position = grid.get_point_position(cell)
			break
	driver.facing = 0.0
	await physics_frame
	driver.set_deployment_pending(false)
	driver.entry_remaining = 0
	driver.invulnerable = 0
	var paints = load("res://scripts/network/unit_paints.gd")
	var painted = GradientTexture1D.new()
	var cache = "RGM_79|test_pilot"
	paints.local_loaded[cache] = true
	paints.local_textures[cache] = {driver.visual.last_texture_paths.Body: {"texture":painted}}
	driver.config.paint_scheme = "test_pilot"
	driver.visual.refresh_layer_textures()
	check(driver.visual.sprites.Body.texture == painted, "local paint active before exit")
	var home = driver.position
	var config = driver.config.duplicate(true)
	driver.hp -= 400
	var original_hp = driver.hp
	driver.ammo[driver.slot] -= 1
	var ammo = driver.ammo.duplicate()
	world._apply_command(driver, {"pilot":"exit"})
	check(driver.on_foot() and driver.hp == 300 and driver.slot == 0, "exit on foot with MG")
	if not driver.on_foot(): quit(1); return
	var hull = world.pilots.hulls[driver.actor_id]
	check(hull.hp == original_hp and hull.position == home and hull.visible and hull.visual.visible, "parked at original position")
	check(driver.position==home and driver.exit_remaining>0, "pilot starts at center")
	var forward=Vector2.from_angle(hull.facing)
	var steady := true
	for i in 15:
		driver.tick(1.0/60.0)
		steady = steady and is_equal_approx(driver.visual.position.y,-driver.elevation)
	check(steady,"exit walk has no visual bob")
	check(driver.position.is_equal_approx(home+forward*32), "walk through front, no side teleport")
	driver.tick(0.25)
	check(driver.position.is_equal_approx(home+forward*64) and driver.exit_remaining==0, "clear hull in front")
	check(hull.visual.sprites.Body.texture == painted and hull.owner_peer == 0, "uncontrolled hull retains driver paint")
	check(hull.visual.attack_clip == "QuitPilot" and not hull.visual.has_node("PilotExhaust"), "exit animation without exhaust")
	hull.tick(0.06)
	hull.visual.update_pose(0.0,true)
	var pulse = hull.visual.sensor_flash
	check(pulse != null and pulse.visible and pulse.tint.g > pulse.tint.r and pulse.intensity > 0.9,"green GM shutdown glint")
	hull.tick(0.19)
	hull.visual.update_pose(0.0,true)
	check(hull.visual.sensor_flash==null and hull.visual.sprites.Head_Close.visible and not hull.visual.sprites.Head.visible, "GM inactive head after flash")
	var head_offset=hull.visual.sprites.Head_Close.position-hull.visual.sprites.Body.position
	var foot_start = driver.position
	for i in 30:
		await physics_frame
		world._apply_command(driver, {"move":Vector2.RIGHT})
		driver.tick(1.0/60.0)
		hull.tick(1.0/60.0)
	check(driver.position.x - foot_start.x > 20 and hull.position==home,"pilot walks independently at normal terrain speed")
	world._apply_command(driver, {})
	hull.tick(0.1)
	hull.visual.update_pose(0.0,true)
	check(hull.visual.attack_clip.is_empty() and hull.visual.sprites.Head_Close.visible,"inactive idle after exit")
	check((hull.visual.sprites.Head_Close.position-hull.visual.sprites.Body.position).is_equal_approx(head_offset),"parked head stays aligned")
	check(not driver.begin_emergency_return("@base"), "no on-foot emergency return")
	for slot in 2:
		driver.switch_weapon(slot)
		driver.tick(0.4)
		driver.visual.update_pose(0.02,true)
		check(driver.visual.sprites.Pilot_MG.visible == (slot == 0) and driver.visual.sprites.Pilot_Bazooka.visible == (slot == 1),"correct weapon sprite")
		var before=driver.ammo[slot]
		driver.order_fire=true
		driver.tick(0.03)
		driver.order_fire=false
		driver.tick(0.04)
		check(driver.ammo[slot] < before and world.projectile_system.active.size()>slot, "fire slot "+str(slot))
	driver.tick(1.0)
	driver.hp=192
	var pilot_ammo=driver.ammo.duplicate()
	world.elapsed += 2
	var near = driver.position
	driver.position += Vector2.RIGHT*400
	check(not world.pilots.transfer(world, driver, true), "cannot board from range")
	driver.position = near
	hull.take_damage(1000, enemy.position, enemy)
	var damaged = hull.hp
	check(damaged < original_hp, "enemy can hit parked vehicle")
	world._apply_command(driver, {"pilot":"board"})
	check(driver.config==config and driver.position==home and driver.hp==damaged and driver.ammo==ammo, "board restores damaged machine with ammo")
	check(hull.awaiting_deployment and not hull.visible, "no duplicate hull")
	check(driver.visual.attack_clip=="EnterPilot" and driver.visual.has_node("PilotExhaust"), "boarding animation and exhaust")
	check(driver.visual.sprites.Body.texture==painted,"paint still applied on reentry")
	check(is_zero_approx(driver.visual.get_node("PilotExhaust").rotation),"lateral startup vents")
	var aligned := true
	var green_flash := false
	var exhaust_after_glint := false
	for i in 115:
		await physics_frame
		world._apply_command(driver, {"move":Vector2.RIGHT if i<60 else Vector2.ZERO})
		driver.tick(1.0/60.0)
		driver.visual.update_pose(0.0,true)
		var head = driver.visual.sprites.Head if driver.visual.sprites.Head.visible else driver.visual.sprites.Head_Close
		aligned = aligned and (head.position-driver.visual.sprites.Body.position).is_equal_approx(head_offset)
		var light = driver.visual.sensor_flash
		if light != null and light.visible and light.tint.g > light.tint.r: green_flash = true
		var vent = driver.visual.pilot_exhaust
		if vent != null and vent.visible and not exhaust_after_glint:
			check(green_flash and driver.visual.sprites.Head.visible and light == null, "visor lights before exhaust")
			exhaust_after_glint = true
	check(exhaust_after_glint and driver.visual.pilot_exhaust == null, "startup exhaust plays once and clears")
	check(aligned,"head and torso aligned across startup visor swap")
	check(green_flash and driver.visual.sensor_flash==null,"single green startup glint clears")
	driver.visual.update_pose(0.0,true)
	check(driver.position==home and driver.velocity==Vector2.ZERO, "boarding does not inherit pilot motion or jump")
	check(driver.visual.attack_clip.is_empty() and driver.visual.sprites.Head.visible and not driver.visual.sprites.Head_Close.visible, "startup finished, GM active")
	world.elapsed += 2
	world._apply_command(driver, {"pilot":"exit"})
	check(driver.hp==192 and driver.ammo==pilot_ammo and world.actors.size()==3, "pilot health and ammo persist")
	hull.take_damage(1000000, enemy.position, enemy)
	world.elapsed += 2
	check(driver.hp>0 and not world.pilots.transfer(world, driver, true), "no boarding wrecks")
	driver.take_damage(1000000, enemy.position, enemy)
	check(driver.hp<=0, "pilot can die")
	for unit in ["RGM_79_Commander", "MS_06F", "MS_09", "MS_09R"]:
		enemy.configure(session.default_config(unit))
		enemy.set_deployment_pending(false)
		enemy.entry_remaining = 0
		var v = enemy.visual
		v.play_attack("EnterPilot")
		world.pilots.present(world,enemy,true)
		var eye_positions := []
		var centered := true
		for t in [0.0, 0.25, 0.5, 0.75, 1.0, 1.25]:
			v.attack_time = t
			v.update_pose(0,true)
			var head = v.sprites.Head if v.sprites.Head.visible else v.sprites.Head_Close
			centered = centered and head.position.is_equal_approx(v.sprites.Body.position)
			if t > 0 and v.sprites.has("Eye") and v.sprites.Eye.visible:
				eye_positions.append(v.sprites.Eye.position-head.position)
		check(centered,unit+" head stays centered across startup")
		if unit == "RGM_79_Commander": continue
		check(eye_positions.size()==5 and is_equal_approx(eye_positions[0].y,-2.0) and is_zero_approx(eye_positions[4].y),unit+" eye scans left and returns")
		if eye_positions.size()!=5: continue
		if unit == "MS_06F":
			check(is_equal_approx(eye_positions[2].y,2.0) and is_equal_approx(eye_positions[3].x,eye_positions[4].x),"Zaku horizontal sweep")
		else:
			check(is_equal_approx(eye_positions[1].y,2.0) and is_equal_approx(eye_positions[4].x-eye_positions[3].x,1.5),unit+" cross-shaped sweep")
	print("PILOT failures=",failures)
	quit(failures)
