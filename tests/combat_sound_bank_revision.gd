extends SceneTree
const Bank := preload("res://scripts/core/combat_sound_bank.gd")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var bank := Bank.new()
	var started := Time.get_ticks_msec()
	var task := bank.start()
	WorkerThreadPool.wait_for_task_completion(task)
	print("Decoded ", bank.streams.size(), " sounds, ", bank.bytes, " bytes in ", Time.get_ticks_msec()-started, " ms")
	var passed := bank.bytes <= Bank.MAX_BYTES and bank.streams.size() >= 50
	for file in ["MachineGun_1.ogg", "RailGun_1.ogg", "Dodge_1.ogg"]:
		var path: String = Bank.DIRECTORY + file
		var source := load(path) as AudioStreamOggVorbis
		var decoded := bank.streams.get(path) as AudioStreamWAV
		if not decoded:
			passed = false
			continue
		var voice := source.instantiate_playback()
		voice.start()
		var original := voice.mix_audio(1.0, roundi(source.get_length() * decoded.mix_rate))
		voice.stop()
		var pcm := decoded.data
		var cursor := 0
		var error := 0.0
		var gain: float = bank.gain[path] / 32768.0
		for sample in original:
			var left := pcm.decode_s16(cursor) * gain
			cursor += 2
			var right := left
			if decoded.stereo:
				right = pcm.decode_s16(cursor) * gain
				cursor += 2
			error = maxf(error, maxf(absf(left-sample.x), absf(right-sample.y)))
		print(file, " peak sample error=", error, " duration difference=", absf(source.get_length()-decoded.get_length()))
		passed = passed and error < 0.0001 and absf(source.get_length()-decoded.get_length()) < 0.0001
	await process_frame
	await process_frame
	quit(0 if passed else 1)
