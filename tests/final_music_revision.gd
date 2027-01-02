extends SceneTree
## Run with --audio-driver Dummy to test actual MP3 end-of-stream signals.
var failures := 0

func check(ok: bool, label: String):
	if not ok:
		failures += 1
		push_error(label)

func _initialize(): call_deferred("run")

func run():
	var session = root.get_node("Session")
	var audio = root.get_node("GameAudio")
	var catalog = root.get_node("Catalog")
	for name in ["menu","battle","battle_final"]:
		for path in catalog.music[name]:
			var stream = load(path)
			check(stream is AudioStreamMP3 and stream.get_length()>0 and not stream.loop, "Playable "+path)
	var tracks: Array = catalog.music.battle_final
	var battle := {"gauge":[2500, 10000], "remaining":150.1, "ended":false, "operation":null}
	session.room = {"duration":600}
	audio.enabled = true
	audio.play_music("battle", true)
	audio.update_battle_music(battle, 10000)
	check(audio.category == "battle", "At 25% strength and above 25% time keep the normal playlist")
	battle.gauge[0] -= 1
	audio.update_battle_music(battle, 10000)
	check(audio.category == "battle_final", "Team A below 25%")
	var player: AudioStreamPlayer = audio.music_player
	var first := tracks.find(player.stream.resource_path)
	check(first >= 0 and tracks.size() == 3, "Final playlist")
	print("First ",player.stream.resource_path)
	battle.remaining = 140.0
	battle.gauge[1] = 5
	for i in tracks.size():
		audio.update_battle_music(battle, 10000)
		var stream = player.stream
		check(stream is AudioStreamMP3 and not stream.loop, "Single-track loop must be disabled")
		check(stream.resource_path == tracks[(first + i) % tracks.size()], "Repeated threshold checks do not reshuffle")
		player.seek(maxf(0.0, stream.get_length() - 0.35))
		var limit := Time.get_ticks_msec() + 4000
		while player.stream == stream and Time.get_ticks_msec() < limit:
			await process_frame
		print("Next ",player.stream.resource_path)
		check(player.stream.resource_path == tracks[(first + i + 1) % tracks.size()], "Alternate on natural track end")
	audio.stop_battle()
	check(audio.category == "menu" and audio.final_track == -1, "Playlist reset")
	audio.play_music("battle")
	battle.gauge = [10000, 2499]
	battle.remaining = 500.0
	audio.update_battle_music(battle, 10000)
	check(audio.category == "battle_final", "Team B below 25%")
	audio.play_music("battle")
	battle.gauge[1] = 10000
	battle.remaining = 150.0
	session.room.training = true
	audio.update_battle_music(battle, 10000)
	check(audio.category == "battle", "Training")
	session.room.training = false
	battle.ended = true
	audio.update_battle_music(battle, 10000)
	check(audio.category == "battle", "Finished battle")
	battle.ended = false
	audio.update_battle_music(battle, 10000)
	check(audio.category == "battle_final", "Exactly 25% time")
	audio.stop_battle()
	print("FINAL MUSIC failures=",failures)
	quit(1 if failures else 0)
