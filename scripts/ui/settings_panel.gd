@tool
extends Control
signal closed
signal main_menu_requested
var importing := false
var in_battle := false
@onready var tabs: TabContainer = $Panel/Column/Tabs

func _ready() -> void:
	if Engine.is_editor_hint():
		set_deferred("size", Vector2(1280, 720)); return
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	$Panel/Column/Heading/Close.pressed.connect(close)
	for index in range(5): tabs.set_tab_title(index, ["画面", "声音", "操作与存档", "语言", "调试"][index])
	for key in ["shadows", "particles", "limitWorldPixels", "rotationLock", "performanceStats", "debug"]:
		var button = find_child(key, true, false)
		button.button_pressed = Session.settings[key]
		button.toggled.connect(func(value): Session.set_setting(key, value))
	find_child("particles", true, false).tooltip_text = "控制额外粒子和拖尾；推进器尾焰、爆炸、命中与格斗反馈始终显示"
	var quality = tabs.get_node("Visual/QualityRow/Quality")
	for title in ["自动", "高画质", "均衡", "性能优先"]: quality.add_item(title)
	quality.select(["auto", "high", "balanced", "performance"].find(Session.settings.graphicsQuality))
	quality.item_selected.connect(func(index): Session.set_setting("graphicsQuality", ["auto", "high", "balanced", "performance"][index]))
	var fps = tabs.get_node("Visual/FPSRow/FPS")
	for title in ["30 FPS", "60 FPS", "120 FPS", "不限"]: fps.add_item(title)
	fps.select([30, 60, 120, 0].find(int(Session.settings.fps)))
	fps.item_selected.connect(func(index): Session.set_setting("fps", [30, 60, 120, 0][index]))
	var fullscreen = tabs.get_node("Visual/Switches/Fullscreen")
	fullscreen.button_pressed = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	fullscreen.toggled.connect(func(value): DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if value else DisplayServer.WINDOW_MODE_WINDOWED))
	var touch = tabs.get_node("Controls/Touch")
	for title in ["触屏操作：自动", "触屏操作：始终显示", "触屏操作：关闭"]: touch.add_item(title)
	touch.select(["auto", "on", "off"].find(Session.settings.touch))
	touch.item_selected.connect(func(index): Session.set_setting("touch", ["auto", "on", "off"][index]))
	var locale = tabs.get_node("Language/Locale")
	for title in ["简体中文", "English", "日本語"]: locale.add_item(title)
	locale.select(["zh", "en", "ja"].find(Session.settings.language))
	locale.item_selected.connect(func(index): Session.set_setting("language", ["zh", "en", "ja"][index]); TranslationServer.set_locale(["zh", "en", "ja"][index]))
	var track = tabs.get_node("Sound/Track")
	track.add_item("随机播放战斗音乐")
	for index in range(Catalog.music.battle.size()): track.add_item("战斗音乐 %02d" % (index + 1))
	track.item_selected.connect(func(index):
		if index > 0:
			GameAudio.music_player.stream = load(Catalog.music.battle[index - 1])
			GameAudio.music_player.play())
	tabs.get_node("Controls/Export").pressed.connect(func(): importing = false; $Files.file_mode = FileDialog.FILE_MODE_SAVE_FILE; $Files.current_file = "ProjectWar-profile.json"; $Files.popup_centered_ratio(0.8))
	tabs.get_node("Controls/Import").pressed.connect(func(): importing = true; $Files.file_mode = FileDialog.FILE_MODE_OPEN_FILE; $Files.popup_centered_ratio(0.8))
	$Files.file_selected.connect(_profile_file)
	$Panel/Column/Footer/Hint.text = "设置即时生效 · 战斗继续运行" if in_battle else "设置即时生效 · 自动保存"
	$Panel/Column/Footer/MainMenu.pressed.connect(func(): main_menu_requested.emit())
	if Gamepad.active:$Panel/Column/Heading/Close.call_deferred("grab_focus")

func _profile_file(path: String) -> void:
	var status = tabs.get_node("Controls/StorageStatus")
	if importing:
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not parsed is Dictionary or not parsed.get("formation") is Array:
			status.text = "不是有效的 ProjectWar 存档"
			return
		var previous: String = Session.save_path
		Session.save_path = path
		Session.load_profile()
		Session.save_path = previous
		Session.save_profile()
		status.text = "存档已导入"
	else:
		var previous: String = Session.save_path
		Session.save_path = path
		var success: bool = Session.save_profile()
		Session.save_path = previous
		status.text = "存档已导出" if success else Session.save_error

func close() -> void:
	closed.emit()
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint(): return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
