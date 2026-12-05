extends SceneTree
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var session = root.get_node("Session"); var audio = root.get_node("GameAudio"); var catalog = root.get_node("Catalog")
	session.reset_formation(); session.create_room(); session.room.team_size = 1; session.room.enemies = 1
	var screen = load("res://scenes/battle/battle_screen.tscn").instantiate(); root.add_child(screen)
	audio.music_player.stop()
	var bus := AudioServer.get_bus_index("Sfx")
	AudioServer.set_bus_mute(bus, false); AudioServer.set_bus_volume_db(bus, -12)
	AudioServer.set_bus_mute(0, false); AudioServer.set_bus_volume_db(0, -12)
	await create_timer(0.1).timeout
	audio.play_at(catalog.audio.get("lock"), screen.world.player.position, screen.world.player.position)
	var peak := -200.0
	for index in range(30):
		await create_timer(0.03).timeout
		peak = maxf(peak, AudioServer.get_bus_peak_volume_left_db(bus, 0))
	print("SPATIAL AUDIO peak dB: ", peak, " world shared: ", audio.audio_view.world_2d == screen.world.get_world_2d())
	var passed: bool = peak > -80 and audio.audio_view.world_2d == screen.world.get_world_2d()
	audio.apply_settings(); screen.queue_free(); await process_frame; quit(0 if passed else 1)