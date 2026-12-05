extends Node
var underwater := false
var water_filter := AudioEffectLowPassFilter.new()
var audio_view: SubViewport
var audio_root: Node2D
var listener_node: AudioListener2D
var music_player: AudioStreamPlayer
var pool: Array[AudioStreamPlayer2D] = []
var cursor := 0
var category := ""
var enabled := DisplayServer.get_name() != "headless"
var sound_cache: Dictionary = {}
var recent: Dictionary = {}
var engines: Array[AudioStreamPlayer2D] = []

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
	Session.settings_changed.connect(apply_settings)
	apply_settings()
	play_music("menu")

func apply_settings() -> void:
	Engine.max_fps = int(Session.settings.fps)
	if OS.has_feature("android"): DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_LANDSCAPE if Session.settings.rotationLock else DisplayServer.SCREEN_SENSOR)
	for pair in [["Master", "master"], ["Music", "music"], ["Sfx", "sfx"], ["Footsteps", "footsteps"], ["Propulsion", "propulsion"]]:
		var value := float(Session.settings[pair[1]])
		var index := AudioServer.get_bus_index(pair[0])
		AudioServer.set_bus_mute(index, value <= 0)
		AudioServer.set_bus_volume_db(index, linear_to_db(maxf(value, 0.0001)))

func play_music(next: String, force: bool = false) -> void:
	if next == category and not force: return
	category = next
	if not enabled: return
	var tracks: Array = Catalog.music.get(category, [])
	if tracks.is_empty(): return
	music_player.stream = load(tracks.pick_random())
	music_player.play()

func play_at(sound, point: Vector2, listener: Vector2, bus: String = "Sfx", volume: float = 1.0) -> void:
	if not enabled or sound == null: return
	listener_node.position = listener
	var file: String = sound.get("file", "") if sound is Dictionary else str(sound)
	if file.is_empty() or point.distance_squared_to(listener) > 2250000: return
	var now := Time.get_ticks_msec()
	var key := file + str(Vector2i(point / 300))
	if now - int(recent.get(key, -1000)) < 40: return
	recent[key] = now
	if recent.size() > 512: recent.clear()
	if not sound_cache.has(file): sound_cache[file] = load(file)
	var voice := pool[cursor % pool.size()]
	cursor += 1
	voice.bus = bus
	voice.stream = sound_cache[file]
	voice.position = point
	var level: float = float(sound.get("volume", 0.5)) if sound is Dictionary else 0.5
	voice.volume_db = linear_to_db(maxf(0.001, level * volume))
	voice.play()

func stop_battle() -> void:
	set_underwater(false)
	for voice in pool + engines: voice.stop()
	audio_view.world_2d = World2D.new()
	play_music("menu")

func update_engines(actors: Array, listener: Vector2) -> void:
	if not enabled: return
	listener_node.position = listener
	var active: Array = actors.filter(func(actor): return actor.hp > 0 and (actor.boosting or actor.motor.hover and actor.velocity.length_squared() > 25) and actor.position.distance_squared_to(listener) < 1440000)
	active.sort_custom(func(a, b): return a.position.distance_squared_to(listener) < b.position.distance_squared_to(listener))
	for index in range(engines.size()):
		var voice: AudioStreamPlayer2D = engines[index]
		if index >= active.size(): voice.stop(); continue
		var actor = active[index]
		var sound = actor.model.audio.get("boost", Catalog.audio.get("boost"))
		if sound == null: continue
		var file: String = sound.get("file", "")
		voice.position = actor.position; voice.volume_db = linear_to_db(float(sound.get("volume", 0.3)) * 0.35)
		if not voice.playing or voice.get_meta("file", "") != file:
			voice.stream = load(file); voice.set_meta("file", file); voice.play()

func attach_world(world: Node2D) -> void:
	audio_view.world_2d = world.get_world_2d()
	listener_node.position = world.player.position

func set_underwater(wet: bool) -> void:
	underwater = wet
func _process(delta: float) -> void:
	water_filter.cutoff_hz = lerpf(water_filter.cutoff_hz,850.0 if underwater else 22000.0,1-exp(-delta/0.12))
