extends SceneTree
var failed := 0
var checks := 0
var world
func _initialize() -> void: call_deferred("run")
func check(value: bool, title: String) -> void:
	checks += 1; print("PASS: " if value else "FAIL: ", title)
	if not value: failed += 1
func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation(); session.create_room(); session.room.team_size = 1; session.room.enemies = 1
	world = load("res://scripts/battle_world.gd").new(); root.add_child(world)
	world.set_physics_process(false); world.ai_enabled = false
	await physics_frame
	var a = world.player; var b = world.actors[1]
	a.configure(session.default_config("RGM_79")); b.configure(session.default_config("RGM_79"))
	a.position = Vector2(4000, 3000); b.position = Vector2(4100, 3000)
	a.invulnerable = 0; b.invulnerable = 0; a.facing = 0; b.facing = PI
	a.slot = 0; b.slot = 0; a.arsenal.trigger(0); b.arsenal.trigger(0)
	a.arsenal.combo_age = 0.2; b.arsenal.combo_age = 0.2
	check(world.melee_system.try_clash(a, b), "opposed melee enters clash")
	check(not a.clash.is_empty() and not b.clash.is_empty(), "both actors held in shared clash")
	b.is_player = true
	for step in range(20):
		a.order_fire = step % 2 == 0; b.order_fire = false
		world.melee_system.step(0.1)
		if a.clash.is_empty(): break
	check(a.clash.is_empty() and a.arsenal.melee_active() and not a.arsenal.special_stage.is_empty(), "rapid presses win clash and start finisher")
	check(b.stun_remaining > 0, "clash loser locked for finisher")
	a.configure(session.default_config("MS_06K")); b.configure(session.default_config("RGM_79"))
	a.position = Vector2(4000, 3000); b.position = Vector2(4300, 3000); a.facing = 0; b.invulnerable = 0
	# Physics is paused here, so the visibility tick cannot reveal the relocated target.
	b.fog_hidden = false
	world.spatial.rebuild(world.actors)
	var missile: int = a.weapon_ids.find("ZN_MS_06K_BigGun")
	check(missile >= 0, "Zaku Cannon Big Gun imported")
	a.slot = missile; a.order_target = b.position; a.order_zoom = 0.8
	b.set_deployment_pending(true)
	b.position = Vector2(4300,3000)
	world.spatial.rebuild(world.actors)
	a.arsenal._update_lock(missile, 0.5)
	check(a.arsenal.lock_progress[missile] == 0, "missiles ignore units still in deployment")
	b.set_deployment_pending(false)
	a.set_deployment_pending(false)
	a.order_target = b.position + Vector2(138 / a.order_zoom, 0)
	a.arsenal._update_lock(missile, 0.5)
	check(a.arsenal.lock_progress[missile] == 0, "outside enlarged missile circle")
	a.order_target = b.position + Vector2(136 / a.order_zoom, 0)
	a.arsenal._update_lock(missile, 0.5)
	check(a.arsenal.lock_progress[missile] > 0 and a.arsenal.guided_target(missile) == null, "partial missile lock does not guide")
	for step in range(30): a.arsenal._update_lock(missile, 0.1)
	check(a.arsenal.guided_target(missile) == b, "continuous aim completes missile lock")
	a.order_target = Vector2(8000, 5000); a.arsenal._update_lock(missile, 0.1)
	check(a.arsenal.guided_target(missile) == null and a.arsenal.lock_progress[missile] == 0, "moving aim off target breaks lock")
	a.configure(session.default_config("RTX_440")); b.configure(session.default_config("RGM_79")); b.shield_hp = 0; b.invulnerable = 0
	a.position = Vector2(4000, 3000); a.facing = 0; a.visual.rotation = 0; a.visual.update_pose(0)
	var flame_index: int = a.weapon_ids.find("EF_RTX_440_Flamethrower")
	var weapon: Dictionary = a.weapon_data(flame_index).duplicate(true); weapon.runtime_slot = flame_index
	var origin: Vector2 = a.visual.muzzle_position(flame_index)
	b.position = origin + Vector2(120, 0); world.spatial.rebuild(world.actors)
	var before: float = b.hp
	world.projectile_system.fire(a, origin, Vector2.RIGHT, weapon); world.projectile_system.step(0.1)
	check(b.hp < before and b.burn_remaining > 0, "attached flamethrower applies pulse damage and burn")
	check(world.projectile_system.flames.size() == 1, "flame is a persistent attached emitter")
	a.guarding = true; world.projectile_system.step(0.1)
	check(world.projectile_system.flames.is_empty(), "guard cancels active flame")
	var hq: Dictionary = {}
	for building in world.city.buildings.values():
		if building.headquarters and building.owner == 1: hq = building; break
	before = world.gauge[1]
	world.city.damage_building(hq.body, {"damageComponents": {"shell": 5000}}, a)
	check(world.gauge[1] < before and hq.hp < hq.max_hp, "enemy HQ damage reduces durability and team strength together")
	before = world.gauge[1]; world.city.damage_building(hq.body, {"damageComponents": {"shell": 5000}}, b)
	check(world.gauge[1] == before, "friendly HQ immune to friendly fire")
	var formation: Dictionary = world.ai_formations[b.actor_id]
	check(formation.slots.size() == 4, "AI owns four formation slots")
	for config in formation.slots:
		if not config.is_empty(): check(not root.get_node("Catalog").index[config.unit].wip, "AI excludes source WIP units")
	b.is_player = false; b.configure(formation.slots[0]); b.invulnerable = 0; b.die(a)
	check(formation.ready[0] > world.elapsed + 10, "AI destroyed slot receives COST cooldown")
	b.respawn_remaining = 0; world._physics_process(0.016)
	check(b.hp > 0 and int(formation.active) == 1, "AI switches to next ready formation unit")
	world.queue_free(); await process_frame; await process_frame
	print("SPECIAL COMBAT ", checks, " checks, ", failed, " failures"); quit(failed)
