extends Control
signal closed
signal main_menu_requested
var importing := false
var in_battle := false
@onready var tabs: TabContainer = $Panel/Column/Tabs

func _ready() -> void:
	$Panel/Column/Heading/Close.pressed.connect(close)
	for index in range(5): tabs.set_tab_title(index, ["画面", "声音", "操作与存档", "语言", "调试"][index])
	for key in ["master", "music", "sfx", "footsteps", "propulsion"]:
		var row = tabs.get_node("Sound/" + key + "Row")
		var slider = row.get_node(key)
		row.remove_child(slider); slider.queue_free()
		row.get_node("Value").hide()
		var volume = preload("res://scripts/ui/volume_steps.gd").new()
		volume.name = key; volume.setting = key
		row.add_child(volume); row.move_child(volume, 1)
	for key in ["shadows", "particles", "limitWorldPixels", "rotationLock", "performanceStats", "debug"]:
		var button = find_child(key, true, false)
		button.button_pressed = Session.settings[key]
		button.toggled.connect(func(value): Session.set_setting(key, value))
	find_child("particles", true, false).tooltip_text = "控制额外粒子和拖尾；推进器尾焰、爆炸、命中与格斗反馈始终显示"
	var quality = tabs.get_node("Visual/Quality")
	for title in ["自动", "高画质", "均衡", "性能优先"]: quality.add_item(title)
	quality.select(["auto", "high", "balanced", "performance"].find(Session.settings.graphicsQuality))
	quality.item_selected.connect(func(index): Session.set_setting("graphicsQuality", ["auto", "high", "balanced", "performance"][index]))
	var fps = tabs.get_node("Visual/FPS")
	for title in ["30 FPS", "60 FPS", "120 FPS", "不限"]: fps.add_item(title)
	fps.select([30, 60, 120, 0].find(int(Session.settings.fps)))
	fps.item_selected.connect(func(index): Session.set_setting("fps", [30, 60, 120, 0][index]))
	var fullscreen = tabs.get_node("Visual/Fullscreen")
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
	_organize()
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
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()

func _organize() -> void:
	var w = preload("res://scripts/ui/menu_widgets.gd")
	var panel_style = w.style("102530", "4d8497")
	panel_style.set_content_margin_all(20)
	$Panel.add_theme_stylebox_override("panel", panel_style)
	$Panel/Column.add_theme_constant_override("separation",16)
	$Panel/Column/Heading/Title.text="设 置"
	tabs.add_theme_font_size_override("font_size",16)
	tabs.add_theme_stylebox_override("tab_selected",w.style("14566b","66d7e7"))
	tabs.add_theme_stylebox_override("tab_unselected",w.style("162f3c","365565"))
	for page in tabs.get_children():
		page.add_theme_constant_override("separation",10)
	# Display options use aligned label/value rows, followed by a two-column switch grid.
	var visual = tabs.get_node("Visual")
	for pair in [["QualityLabel","Quality"],["FPSLabel","FPS"]]:
		var row := HBoxContainer.new(); visual.add_child(row); visual.move_child(row,0 if pair[0]=="QualityLabel" else 1)
		var caption = visual.get_node(pair[0]);var option = visual.get_node(pair[1])
		caption.reparent(row);caption.custom_minimum_size.x=160
		option.reparent(row);option.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var grid := GridContainer.new();grid.columns=2;grid.add_theme_constant_override("h_separation",16);grid.add_theme_constant_override("v_separation",12);visual.add_child(grid)
	for child in visual.get_children():
		if child is CheckButton:
			child.reparent(grid);child.size_flags_horizontal=Control.SIZE_EXPAND_FILL;child.custom_minimum_size=Vector2(300,48)
	var controls = tabs.get_node("Controls")
	var help = controls.get_node("Keys")
	help.add_theme_font_size_override("font_size",14)
	help.add_theme_color_override("font_color",Color("a9cbd8"))
	var scroll := ScrollContainer.new();scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL;scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	controls.add_child(scroll);controls.move_child(scroll,0);help.reparent(scroll);help.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var footer := HBoxContainer.new();footer.name="Footer";$Panel/Column.add_child(footer)
	var hint := Label.new();hint.text="设置即时生效 · 战斗继续运行" if in_battle else "设置即时生效 · 自动保存";hint.size_flags_horizontal=Control.SIZE_EXPAND_FILL;hint.add_theme_color_override("font_color",Color("8db4c3"));footer.add_child(hint)
	var back := Button.new();back.name="MainMenu";back.text="返回主菜单";back.custom_minimum_size=Vector2(170,42);footer.add_child(back)
	back.pressed.connect(func():main_menu_requested.emit())
