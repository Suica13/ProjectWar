extends SceneTree
var failures := 0
var checks := 0
func _initialize() -> void: call_deferred("run")
func check(value: bool, label: String) -> void:
	checks += 1; print("PASS: " if value else "FAIL: ", label)
	if not value: failures += 1
func run() -> void:
	var session = root.get_node("Session"); var catalog = root.get_node("Catalog")
	session.reset_formation(); session.create_room()
	var config: Dictionary = session.default_config("RGM_79")
	var original: Dictionary = session.model(config)
	var beam: int = original.weapons.find_custom(func(w): return w.id == "EF_BeamSprayGun")
	var grenade: int = original.weapons.find_custom(func(w): return w.id == "Common_Grenade_A")
	config.main_slots = [0, beam, grenade]
	var custom: Dictionary = session.model(config)
	check(custom.main_slots.size() == 3 and int(custom.main_slots[1]) == beam and int(custom.main_slots[2]) == grenade, "custom gun and reserved grenade slot are active")
	check(original.main_slots.size() == 2, "cached default loadout stays unchanged")
	var with_shield: int = custom.cost; config.shield = false
	var unshielded: Dictionary = session.model(config)
	check(float(unshielded.unit.shield.hp) == 0 and unshielded.cost < with_shield, "removing shield changes HP and COST")
	config.main_slots = [9999, 9999, 9999]
	var repaired: Dictionary = session.model(config)
	check(repaired.main_slots.size() == 2 and int(repaired.main_slots[0]) == 0, "invalid imported equipment falls back to legal slots")
	check(original.unit.godotMotion.reload.size() == 31 and original.unit.godotMotion.has("left"), "original reload and side boost motion baked")
	session.room.ready = true; session.room.unit_cost_limit = 300
	check(not session.can_start() and not session.formation_issues().is_empty(), "room COST restriction blocks invalid player formation")
	session.formation[3] = session.default_config("MS_09")
	session.room.unit_cost_limit = 0; session.room.faction = true
	check(not session.can_start(), "faction room rejects mixed faction player formation")
	session.room.faction = false; session.room.formation_cost_limit = 1000
	check(not session.can_start(), "formation total COST restriction enforced")
	session.room.formation_cost_limit = 0; session.room.team_size = 1; session.room.enemies = 1
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate(); root.add_child(screen)
	var world = screen.world; world.ai_enabled = false; world.set_physics_process(false); screen.set_physics_process(false); screen.set_process(false)
	check(not world.transport.submit_command(-1, {"fire": true}), "local authority rejects invalid actor IDs")
	check(not world.transport.submit_command(0, {"target": Vector2(NAN, 0)}), "local authority rejects non-finite target coordinates")
	check(world.transport.submit_command(0, {"move": Vector2.RIGHT, "fire": true}), "player and AI share command adapter")
	var snapshots: Array = []
	world.transport.snapshot_received.connect(func(snapshot): snapshots.append(snapshot))
	world.transport.request_snapshot()
	check(snapshots.size() == 1 and snapshots[0].actors.size() == 2 and snapshots[0].schema == 1, "authority snapshot includes stable actor state")
	world.player.hp -= 100
	check(snapshots[0].actors[0].hp != world.player.hp, "snapshot does not alias mutable live HP")
	var viewport: SubViewport = screen.get_node("WorldView/WorldViewport")
	await process_frame; await process_frame
	var view_before: Vector2 = Vector2(viewport.size) / world.camera.zoom
	var hud_size: Vector2 = screen.hud.size
	session.settings.limitWorldPixels = true; screen._apply_settings()
	await process_frame; await process_frame
	var view_after: Vector2 = Vector2(viewport.size) / world.camera.zoom
	check(view_before.distance_to(view_after) < 3, "half-resolution world preserves field of view")
	check(screen.hud.size == hud_size and screen.view_shrink == 2, "half-resolution world keeps full-resolution HUD")
	session.settings.limitWorldPixels = false; screen._apply_settings()
	var target = world.actors[1]; target.configure(session.default_config("RGM_79")); target.position = Vector2(980, 3260); target.team = 0
	target.entry_remaining = 0; target.velocity = Vector2.ZERO
	target.hp = target.attributes.hp * 0.5; target.energy = 100; target.invulnerable = 0
	target.order_move = Vector2.ZERO; target.order_fire = false; target.order_secondary = false; target.boosting = false
	world.spatial.rebuild(world.actors)
	var hp: float = target.hp
	world._step_objectives(2.0); check(target.hp == hp, "HQ recovery waits two stationary seconds")
	world._step_objectives(1.0); check(is_equal_approx(target.hp, hp + target.attributes.hp * 0.05), "HQ recovery restores five percent HP per second")
	world.queue_free(); screen.queue_free(); await process_frame; await process_frame
	print("INTEGRATION ", checks, " checks, ", failures, " failures"); quit(failures)