extends RefCounted
## A single worker owns this bank until the main thread joins it. Keep music,
## looping engines and large user clips on their original streaming path.
const DIRECTORY := "res://assets/sounds/"
const MAX_SECONDS := 5.0
const MAX_BYTES := 16 * 1024 * 1024

var streams := {}
var gain := {}
var bytes := 0

func start() -> int:
	# Resource lookup stays on the main thread. Only decoding uses a worker.
	var sources := {}
	var files := ResourceLoader.list_directory(DIRECTORY)
	files.sort()
	for file in files:
		if file.get_extension().to_lower() != "ogg": continue
		var path := DIRECTORY + file
		var source := load(path) as AudioStreamOggVorbis
		if not source or source.loop or source.get_length() > MAX_SECONDS: continue
		sources[path] = source
	return WorkerThreadPool.add_task(_prepare.bind(sources), false, "Decode combat audio")

func _prepare(sources: Dictionary) -> void:
	for path in sources:
		decode(path, sources[path])

func decode(path: String, source: AudioStreamOggVorbis) -> void:
	# mix_audio resamples at the mixer rate. Preserve stereo and compensate
	# for overshoot in the decoded signal rather than clipping the peaks.
	var rate := int(AudioServer.get_mix_rate())
	var count := roundi(source.get_length() * rate)
	if count <= 0 or count * 2 > MAX_BYTES - bytes: return
	var playback := source.instantiate_playback()
	if not playback: return
	playback.start()
	var samples := playback.mix_audio(1.0, count)
	playback.stop()
	# Godot reports a few fewer frames at EOF (resampler delay).
	# mix_audio returns only the audible prefix. Keep the track duration.
	if samples.is_empty() or absi(samples.size() - count) > 32: return
	samples.resize(count)
	var stereo := false
	var peak := 1.0
	for frame in samples:
		if frame.x != frame.y: stereo = true
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	var size := samples.size() * (4 if stereo else 2)
	if size > MAX_BYTES - bytes: return
	var data := PackedByteArray()
	data.resize(size)
	var scale := 32767.0 / peak
	var cursor := 0
	for frame in samples:
		data.encode_s16(cursor, roundi(frame.x * scale))
		cursor += 2
		if stereo:
			data.encode_s16(cursor, roundi(frame.y * scale))
			cursor += 2
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = stereo
	wav.data = data
	streams[path] = wav
	gain[path] = peak * (32768.0 / 32767.0)
	bytes += size
