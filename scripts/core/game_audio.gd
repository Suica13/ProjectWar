extends Node
var underwater := false
var water_filter := AudioEffectLowPassFilter.new()
var audio_view: SubViewport
var audio_root: Node2D
var listener_node: AudioListener2D
var music_player: AudioStreamPlayer
var pool: Array[AudioStreamPlayer2D] = []
var cursor := 0
var local_cursor := 0
var category := ""
var final_track := -1
var enabled := DisplayServer.get_name() != "headless"
const SoundBank := preload("res://scripts/core/combat_sound_bank.gd")
var _bank := SoundBank.new()
var _bank_task := -1
var _pcm_gain := {}
var _pcm := {}
var sound_cache: Dictionary = {}
var recent: Dictionary = {}
var engines: Array[AudioStreamPlayer2D] = []
var engine_owners := PackedInt32Array()
var engine_streams: Dictionary = {}
var engine_candidates: Array[WarCombatActor] = []
var engine_distances := PackedFloat32Array()
var engine_assignments := PackedInt32Array()
var track_fades: Array[Tween] = []
var engine_play_starts := 0
var sound_loads := 0


# Non-spatial cues never compete with nearby weapons for a world voice.
var feedback: Array[AudioStreamPlayer] = []
var feedback_index := 0
var ambience: AudioStreamPlayer
var last_ui_frame := -1
const WAV_CUES := ["incoming_chat","service_start"]

func cue(id: String, gain := 0.55) -> void:
	if not enabled or feedback.is_empty(): return
	var frame := Engine.get_process_frames()
	if id == "button" and frame == last_ui_frame: return
	last_ui_frame = frame
	var extension := "wav" if id in WAV_CUES else "ogg"
	play_global("res://assets/audio/feedback/%s.%s" % [id,extension],gain)

func play_global(path: String, gain := 1.0) -> void:
	if not enabled or feedback.is_empty(): return
	if not sound_cache.has(path): sound_cache[path] = load(path)
	var voice := feedback[feedback_index]
	feedback_index = (feedback_index + 1) % feedback.size()
	voice.stream = sound_cache[path]
	voice.volume_db = linear_to_db(gain)
	voice.play()

func _watch_button(node: Node) -> void:
	if node is Button and not node is CheckBox and not node is CheckButton:
		if not node.pressed.is_connected(_button_sound): node.pressed.connect(_button_sound)
	# Godot creates a PopupPanel (also a Window) for every hover tooltip.
	# Only actual dialogs and option menus receive the panel cue.
	elif node is AcceptDialog or node is PopupMenu:
		var panel_cue := cue.bind("panel")
		if not node.about_to_popup.is_connected(panel_cue): node.about_to_popup.connect(panel_cue)

func _button_sound() -> void:
	cue.call_deferred("button", 0.32)

func _ready() -> void:
	audio_view = SubViewport.new(); audio_view.name = "AudioWorld"; audio_view.size = Vector2i(2, 2)
	audio_view.disable_3d = true; audio_view.render_target_update_mode = SubViewport.UPDATE_DISABLED; audio_view.audio_listener_enable_2d = true; add_child(audio_view)
	audio_root = Node2D.new(); audio_view.add_child(audio_root)
	listener_node = AudioListener2D.new(); audio_root.add_child(listener_node); listener_node.make_current()
	for bus_name in ["Music", "Sfx", "Footsteps", "Propulsion"]:
		if AudioServer.get_bus_index(bus_name) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus_name)
	AudioServer.add_bus(); var environment_bus := AudioServer.bus_count-1
	AudioServer.set_bus_name(environment_bus,"Environment")
	water_filter.cutoff_hz = 22000; water_filter.resonance = 0.6
	AudioServer.add_bus_effect(environment_bus,water_filter)
	AudioServer.move_bus(environment_bus,1)
	for name in ["Sfx","Footsteps","Propulsion"]: AudioServer.set_bus_send(AudioServer.get_bus_index(name),"Environment")
	music_player = AudioStreamPlayer.new()
	music_player.bus = "Music"
	add_child(music_player)
	music_player.finished.connect(func(): play_music(category, true))
	for index in range(48):
		var player := AudioStreamPlayer2D.new()
		player.max_distance = 1500
		pool.append(player)
		audio_root.add_child(player)
	for index in range(12):
		var voice := AudioStreamPlayer2D.new(); voice.bus = "Propulsion"; voice.max_distance = 1200; audio_root.add_child(voice); engines.append(voice)
	engine_owners.resize(engines.size()); engine_owners.fill(-1)
	track_fades.resize(engines.size())
	engine_distances.resize(engines.size()); engine_assignments.resize(engines.size())
	if enabled:
		for i in 8:
			var voice := AudioStreamPlayer.new()
			voice.bus = "Sfx"
			add_child(voice)
			feedback.append(voice)
		ambience = AudioStreamPlayer.new()
		ambience.bus = "Sfx"
		ambience.volume_db = -12
		add_child(ambience)
		get_tree().node_added.connect(_watch_button)
	Session.settings_changed.connect(apply_settings)
	apply_settings()
	if enabled and not "--stream-sfx" in OS.get_cmdline_user_args():
		_bank_task = _bank.start()
	play_music("menu")
	if "--mute-audio" in OS.get_cmdline_user_args(): AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), true)

func apply_settings() -> void:
	Engine.max_fps = int(Session.settings.fps)
	if OS.has_feature("android"): DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_LANDSCAPE if Session.settings.rotationLock else DisplayServer.SCREEN_SENSOR)
	for pair in [["Master", "master"], ["Music", "music"], ["Sfx", "sfx"], ["Footsteps", "footsteps"], ["Propulsion", "propulsion"]]:
		var value := float(Session.settings[pair[1]])
		var index := AudioServer.get_bus_index(pair[0])
		AudioServer.set_bus_mute(index, value <= 0)
		AudioServer.set_bus_volume_db(index, linear_to_db(maxf(value, 0.0001)))

	if "--mute-audio" in OS.get_cmdline_user_args(): AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), true)

func update_battle_music(world, maximum: int) -> void:
	if category != "battle" or world.ended or Session.room.get("training", false): return
	var duration := float(Session.room.get("duration", 300))
	var low_time: bool = duration > 0 and world.remaining <= duration * 0.25
	# Operations use objectives in place of team strength gauges.
	var low_strength: bool = world.operation == null and mini(world.gauge[0], world.gauge[1]) * 4 < maximum
	if low_strength or low_time:
		play_music("battle_final")

func play_music(next: String, force: bool = false) -> void:
	if next == category and not force: return
	if next != category: final_track = -1
	category = next
	if not enabled: return
	var tracks: Array = Catalog.music.get(category, [])
	if tracks.is_empty(): return
	if category == "battle_final":
		# Randomize only the opening track, then advance on each finished signal.
		final_track = randi_range(0, tracks.size() - 1) if final_track < 0 else (final_track + 1) % tracks.size()
		music_player.stream = load(tracks[final_track])
	else:
		music_player.stream = load(tracks.pick_random())
	music_player.play()

func play_at(sound, point: Vector2, listener: Vector2, bus: String = "Sfx", volume: float = 1.0, local_priority: bool = false) -> void:
	if not enabled or sound == null: return
	if point.distance_squared_to(listener) > 2250000: return
	listener_node.position = listener
	var file: String = sound.get("file", "") if sound is Dictionary else str(sound)
	if file.is_empty(): return
	var now := Time.get_ticks_msec()
	var key := file + str(Vector2i(point / 300)) + (":local" if local_priority else ":world")
	if now - int(recent.get(key, -1000)) < 40: return
	recent[key] = now
	if recent.size() > 512: recent.clear()
	if not _pcm.has(file) and not sound_cache.has(file): sound_cache[file] = load(file); sound_loads += 1
	var start := 0 if local_priority else 12
	var count := 12 if local_priority else pool.size() - 12
	var next := local_cursor if local_priority else cursor
	var voice := pool[start + next % count]
	for offset in range(count):
		var candidate := pool[start + (next + offset) % count]
		if not candidate.playing:
			voice = candidate
			break
	if local_priority: local_cursor += 1
	else: cursor += 1
	voice.bus = bus
	voice.stream = _pcm[file] if _pcm.has(file) else sound_cache[file]
	voice.position = point
	var level: float = float(sound.get("volume", 0.5)) if sound is Dictionary else 0.5
	voice.volume_db = linear_to_db(maxf(0.001, level * volume) * float(_pcm_gain.get(file, 1.0)))
	voice.play()

func stop_battle() -> void:
	set_underwater(false)
	for i in track_fades.size(): _cancel_track_fade(i)
	for voice in pool: voice.stop()
	for voice in engines: voice.stop()
	engine_owners.fill(-1)
	engine_candidates.clear()
	recent.clear()
	audio_view.world_2d = World2D.new()
	play_music("menu")

func _cancel_track_fade(index: int) -> void:
	if track_fades[index] == null: return
	track_fades[index].kill()
	track_fades[index] = null

func _release_engine(index: int) -> void:
	if engine_owners[index] == -1: return
	engine_owners[index] = -1
	var voice := engines[index]
	if not voice.playing: return
	if voice.bus != &"Footsteps":
		voice.stop()
		return
	# ProjectDuel uses one track recording per vehicle, fading out on stop.
	var fade := create_tween()
	track_fades[index] = fade
	fade.tween_property(voice, "volume_db", -65.0, 0.05)
	fade.tween_callback(voice.stop)

func update_engines(actors: Array, listener: Vector2) -> void:
	if not enabled: return
	listener_node.position = listener
	engine_candidates.clear()
	# Bounded nearest-voice selection; no filter/sort allocations and no playback
	# reassignment merely because two units swap their distance order.
	for raw in actors:
		var actor: WarCombatActor = raw
		if actor.hp <= 0 or actor.stun_remaining > 0 or not actor.sfs_unit.is_empty(): continue
		var rolling := actor.motor.track_audio and not actor.in_space and actor.elevation <= 1.1 and not actor.awaiting_deployment
		var hovering := actor.motor.hover and not actor.motor.track_audio
		if not (actor.abilities.evasion > 0 or actor.boosting or (hovering or rolling) and actor.velocity.length_squared() > 25): continue
		var distance := actor.position.distance_squared_to(listener)
		if distance >= 1440000: continue
		var at := engine_candidates.size()
		while at > 0 and distance < engine_distances[at-1]: at -= 1
		if at >= engines.size(): continue
		if engine_candidates.size() == engines.size(): engine_candidates.pop_back()
		engine_candidates.insert(at, actor)
		for i in range(engine_candidates.size()-1, at, -1): engine_distances[i] = engine_distances[i-1]
		engine_distances[at] = distance
	engine_assignments.fill(-1)
	for i in range(engine_candidates.size()):
		var old := engine_owners.find(engine_candidates[i].actor_id)
		if old >= 0: engine_assignments[old] = i
	for i in range(engine_candidates.size()):
		if engine_assignments.has(i): continue
		var free := engine_assignments.find(-1)
		if free >= 0: engine_assignments[free] = i
	for index in range(engines.size()):
		var voice := engines[index]
		var selected := engine_assignments[index]
		if selected < 0:
			_release_engine(index)
			continue
		_cancel_track_fade(index)
		var actor := engine_candidates[selected]
		var tracks := actor.motor.track_audio and not actor.boosting and actor.abilities.evasion <= 0
		var sound_key := "tankMovement" if tracks else "boost"
		voice.bus = "Footsteps" if tracks else "Propulsion"
		var sound = actor.model.audio.get(sound_key, Catalog.audio.get(sound_key))
		if sound == null:
			voice.stop(); engine_owners[index] = -1; continue
		var file: String = sound.get("file", "")
		if file.is_empty():
			voice.stop(); engine_owners[index] = -1; continue
		if not engine_streams.has(file):
			if not sound_cache.has(file): sound_cache[file] = load(file); sound_loads += 1
			# Engine loops use the source, including its exact loop length.
			var stream: AudioStream = sound_cache[file].duplicate()
			if stream is AudioStreamOggVorbis or stream is AudioStreamMP3: stream.loop = true
			elif stream is AudioStreamWAV:
				stream.loop_end = int(stream.get_length()*stream.mix_rate); stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			engine_streams[file] = stream
		voice.position = actor.position
		var gain := float(sound.get("volume", 0.3))
		if tracks:
			if not actor.is_player: gain *= float(sound.get("remoteVolume",0.6))
		else: gain *= 0.35
		voice.volume_db = linear_to_db(gain)
		if engine_owners[index] != actor.actor_id or voice.stream != engine_streams[file] or not voice.playing:
			voice.stream = engine_streams[file]
			voice.play(); engine_play_starts += 1
		engine_owners[index] = actor.actor_id

func attach_world(world: Node2D) -> void:
	audio_view.world_2d = world.get_world_2d()
	listener_node.position = world.player.position

func set_underwater(wet: bool) -> void:
	if underwater == wet: return
	underwater = wet
	if not enabled or ambience == null: return
	if not wet:
		ambience.stop()
		return
	if ambience.stream == null:
		var stream: AudioStreamOggVorbis = load("res://assets/audio/feedback/water.ogg").duplicate()
		stream.loop = true
		ambience.stream = stream
	ambience.play()
func _exit_tree() -> void:
	if _bank_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_bank_task)
		_bank_task = -1

func _process(delta: float) -> void:
	if _bank_task >= 0 and WorkerThreadPool.is_task_completed(_bank_task):
		WorkerThreadPool.wait_for_task_completion(_bank_task)
		_bank_task = -1
		_pcm = _bank.streams
		_pcm_gain = _bank.gain
	var target := 850.0 if underwater else 22000.0
	if absf(water_filter.cutoff_hz-target) > 0.5:
		var next := lerpf(water_filter.cutoff_hz,target,1-exp(-delta/0.12))
		water_filter.cutoff_hz = target if absf(next-target) <= 0.5 else next
