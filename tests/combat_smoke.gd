extends SceneTree
var failed := 0
var checks := 0
var world
var session
func _initialize() -> void: call_deferred("run")
func check(value: bool, title: String) -> void:
	checks += 1
	print("PASS: " if value else "FAIL: ", title)
	if not value: failed += 1
func tick(count: int) -> void:
	for frame in range(count): world._physics_process(1.0 / 60)
func run() -> void:
	session = root.get_node("Session")
	session.save_path = "user://verification_profile.json"
	session.reset_formation(); session.formation[0]["main_slots"] = [0, 1]
	check(session.save_profile(), "profile saves")
	session.reset_formation(); session.load_profile()
	check(session.formation[0].main_slots == [0, 1], "custom equipment survives reload")
	check(session.stats(session.formation[0]).hp == 30000, "GM uses original 30000 HP")
	session.create_room(); session.room.team_size = 1; session.room.enemies = 1
	world = load("res://scripts/battle_world.gd").new(); root.add_child(world)
	world.ai_enabled = false; world.set_physics_process(false)
	await physics_frame
	var a = world.player; var b = world.actors[1]
	b.configure(session.default_config("RGM_79")); b.invulnerable = 0
	a.position = Vector2(4000, 3000); b.position = Vector2(4500, 3000)
	check(world.city.walls.size() == 93 and world.gauge == [5000, 5000], "original map and team strength")
	a.order_move = Vector2.RIGHT; a.order_boost = true; a.motor.step(0.1)
	check(is_equal_approx(a.boost_heat, a.motor.boost_start_use + a.motor.boost_use * 0.1) and a.energy == 0, "boost uses separate heat rather than EN")
	a.order_move = Vector2.ZERO; a.order_boost = false; a.restore(); a.slot = 1
	var emitted := [0]
	a.fired.connect(func(_a,_b,_c,_d): emitted[0] += 1)
	a.order_fire = true
	for frame in range(120): a.arsenal.step(1.0 / 60)
	check(emitted[0] == 1, "beam gun is semi automatic")
	check(a.arsenal.heats[1] > 0 and a.energy == 0, "beam heat does not consume reload EN")
	a.order_fire = false; a.arsenal.step(0.01); a.arsenal.reset()
	var mg: int = a.weapon_ids.find("EF_90mmMG")
	check(mg >= 0, "GM machine gun available")
	if mg >= 0:
		a.ammo[mg] = 0; a.arsenal.reload_weapon(mg)
		check(a.energy == 0 and a.arsenal.reloads[mg] > 0, "machine gun reload consumes reserves instead of EN")
		for frame in range(160): a.arsenal.step(1.0 / 60)
		check(a.ammo[mg] == 30, "magazine refills after reload")
	a.restore(); emitted[0] = 0
	var vulcan: int = a.weapon_ids.find("EF_HeadVulcan")
	if vulcan < 0:
		for index in range(a.weapon_ids.size()):
			if "Vulcan" in a.weapon_ids[index]: vulcan = index; break
	check(vulcan >= 0, "vulcan found")
	if vulcan >= 0:
		a.arsenal.trigger(vulcan)
		for frame in range(130): a.arsenal.step(1.0 / 60)
		check(emitted[0] == 16 and a.capacity(vulcan) >= 16, "vulcan magazine supports full sixteen-shot burst")
	b.restore(); b.invulnerable = 0; b.facing = PI
	var shield: float = b.shield_hp
	b.apply_weapon_hit({"damageComponents": {"shell": 1000}}, a.position, a, true)
	check(b.shield_hp < shield and b.hp == b.attributes.hp, "physical shield absorbs contact")
	b.shield_hp = 10
	b.apply_weapon_hit({"damageComponents": {"shell": 1000}}, a.position, a, true)
	check(b.shield_hp == 0 and b.hp < b.attributes.hp, "shield overflow damages hull")
	b.restore(); b.invulnerable = 0; b.shield_hp = 0
	b.apply_weapon_hit({"damageComponents": {"beam": 10}, "nativePayload": {"DpDamage": 2000}}, a.position, a)
	check(b.stun_remaining > 0 and b.health.knocked_down, "DP threshold causes knockdown")
	for frame in range(130): b.health.step(1.0 / 60)
	check(b.health.protection > 0, "knockdown recovery grants DP protection")
	b.apply_weapon_hit({"damageComponents": {"beam": 10}, "statusBurn": 3}, a.position, a)
	var before: float = b.hp
	b.health.step(0.5)
	check(b.hp < before and b.burn_remaining > 0, "burn drains HP over time")
	a.restore(); a.order_boost = true; a.abilities.step(0.01); a.order_boost = false; a.abilities.step(0.01); a.order_boost = true; a.abilities.step(0.01)
	check(a.abilities.evasion > 0 and a.boost_heat == 100 and not a.boost_exhausted, "double boost triggers emergency evasion for 100 fuel")
	var building: Dictionary = world.city.buildings.values()[0]
	world.city.damage_building(building.body, {"damageComponents": {"shell": 999999}})
	check(building.hp <= 0 and world.city.walls[int(building.index)].size == Vector2.ZERO, "building destruction clears navigation obstacle")
	world.finish_match(); check(world.ended, "match result closes combat")
	world.queue_free(); await process_frame; await process_frame
	print("COMBAT ", checks, " checks, ", failed, " failures")
	quit(failed)