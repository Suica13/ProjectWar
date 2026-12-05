extends SceneTree
func _initialize() -> void: call_deferred("run")
func capture(name: String) -> void:
	for frame in range(3): await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://artifacts/verification/" + name + ".png")
	print("Captured ", name)
func run() -> void:
	var session = root.get_node("Session"); session.reset_formation(); session.create_room(); session.room.team_size = 1; session.room.enemies = 1
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate(); root.add_child(screen)
	screen.selection_remaining = 0; screen._deploy(); screen.intro_remaining = 0; screen.world.suspended = false
	screen.set_physics_process(false); screen.set_process(false)
	var world = screen.world; world.set_physics_process(false); world.ai_enabled = false
	var a = world.player; var b = world.actors[1]
	a.position = Vector2(4000, 3000); b.position = Vector2(4250, 3000); world.camera.position = a.position
	a.configure(session.default_config("MS_07B")); a.facing = 0; a.order_aim = Vector2.RIGHT
	var rod: int = a.weapon_ids.find("ZN_MS_07B_HeatRod"); a.slot = rod; a.arsenal.trigger(rod)
	for frame in range(31): world._physics_process(1.0 / 60)
	world.asset_effect("Explosion_Ground_1", a.position + Vector2(350, 120))
	screen._process(0.1); await capture("fx-heat-rod-explosion")
	a.configure(session.default_config("RTX_440")); a.facing = 0; a.visual.rotation = 0; a.order_aim = Vector2.RIGHT
	var flame: int = a.weapon_ids.find("EF_RTX_440_Flamethrower"); a.slot = flame; a.arsenal.trigger(flame)
	for frame in range(14): world._physics_process(1.0 / 60)
	screen._process(0.1); await capture("fx-flamethrower")
	var found := false
	for entry in root.get_node("Catalog").entries:
		var config: Dictionary = session.default_config(entry.id)
		var model: Dictionary = session.model(config)
		for ability in model.unit.get("abilities", []):
			if ability.type == "overdrive":
				a.configure(config); a.abilities.active = ability; a.abilities.remaining = 30; a.abilities._system_visual(ability); found = true; break
		if found: break
	screen._process(0.1); await capture("fx-system-filter")
	a.invulnerable = 0; a.die(b)
	for frame in range(150): world._physics_process(1.0 / 60)
	screen._process(0.1); await capture("fx-death-static")
	screen.queue_free(); await process_frame; await process_frame; quit()