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
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	var driver = world.player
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
	var config = session.default_config("RGM_79")
	for i in 2:
		var defenses = session.model(config).unit.defenses
		check(defenses.shell.percent == 15.0 and defenses.beam.percent == 12.5, "GM bonuses are applied once")
	var valid := true
	for team in 2:
		for serial in 40:
			var formation = world.ai.make_formation(team,serial)
			var expensive := 0
			for pick in formation:
				if pick.is_empty(): valid = false
				elif session.loadout_cost(pick) >= 400: expensive += 1
			if expensive > 1: valid = false
	check(valid, "80 complete AI rosters with at most one high COST")
	world._apply_command(driver, {"pilot":"exit"})
	driver.tick(0.6)
	world._apply_command(driver, {"move":Vector2.RIGHT,"boost":true})
	driver.tick(0.05)
	check(driver.boosting, "pilot can boost")
	world._apply_command(driver, {})
	driver.switch_weapon(2)
	driver.tick(0.45)
	driver.facing = 0
	driver.visual.rotation = 0
	driver.visual.update_pose(0,true)
	check(driver.slot == 2 and driver.visual.sprites.Pilot_Welder.visible and not driver.visual.sprites.Pilot_MG.visible,"held welding torch")
	for layer in ["Body","Pilot_MG","Pilot_Bazooka","Pilot_Welder"]:
		check(driver.visual.sprites[layer].texture.get_size() == Vector2(41,41),layer + " native canvas")
	enemy.configure(config)
	enemy.set_deployment_pending(false)
	enemy.entry_remaining = 0
	enemy.invulnerable = 0
	enemy.team = driver.team
	var origin = driver.shot_origin("Pilot_Welder")
	enemy.position = origin + Vector2(54,0)
	world.spatial.rebuild(world.actors)
	enemy.hp -= 2000
	var start = enemy.hp
	var events := []
	world.combat_event.connect(func(source,key,info):
		if key == "hitConfirm" and source == driver: events.append(info))
	driver.order_fire = true
	for frame in 60:
		world.elapsed += 1.0/60
		driver.arsenal.step(1.0/60)
	check(enemy.hp == start + 1000 and events.is_empty(), "repair 1000/s without hostile marker, got "+str(enemy.hp-start))
	enemy.team = 1 - driver.team
	start = enemy.hp
	for frame in 60:
		world.elapsed += 1.0/60
		driver.arsenal.step(1.0/60)
	check(enemy.hp == start - 100 and events.size()==10, "damage 100/s with 10 confirmations, got %s, %s"%[start-enemy.hp, events.size()])
	check(world.projectile_system.active.is_empty(), "no projectile spawned")
	enemy.position += Vector2(50,0)
	world.spatial.rebuild(world.actors)
	start = enemy.hp
	for frame in 20: driver.arsenal.step(1.0/60)
	check(enemy.hp == start, "out of reach")
	world.elapsed += 1.0
	events.clear()
	enemy.invulnerable = 1
	var payload := {"type":"melee","trueDamage":10}
	enemy.apply_weapon_hit(payload,origin,driver)
	check(events.is_empty(), "no false positive on invulnerable target")
	enemy.invulnerable = 0
	enemy.apply_weapon_hit(payload,origin,driver)
	check(events.size()==1 and events[0].silent,"silent melee reticle")
	events.clear()
	world.elapsed += 1.0
	for i in 5: enemy.apply_weapon_hit({"type":"shell","trueDamage":5},origin,driver)
	check(events.size()==1 and not events[0].silent,"one audible hit per burst")
	var aim = preload("res://scripts/ui/battle_aim.gd").Reticle.new()
	root.add_child(aim)
	aim.confirm_hit()
	check(aim.hit.visible, "reticle pulses")
	aim._process(0.17)
	check(not aim.hit.visible, "reticle fades")
	quit(1 if failures else 0)
