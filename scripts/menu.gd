extends Control

const SECTIONS = {
	"lobby": {"title": "大厅", "en": "BATTLE LOBBY", "pages": [["lobby", "作战大厅"], ["room", "当前房间"]]},
	"base": {"title": "基地", "en": "BASE FACILITIES", "pages": [["facilities", "设施"], ["formation", "编组"], ["customize", "客制化"], ["dorm", "宿舍"], ["warehouse", "仓库"]]},
	"catalog": {"title": "图鉴", "en": "UNIT CATALOG", "pages": [["catalog", "单位图鉴"], ["weapons", "武器总览"]]},
	"settings": {"title": "设置", "en": "SETTINGS", "pages": [["settings", "设置"]]},
}
var current_section := "lobby"
var current_page := "lobby"
var remembered_pages: Dictionary = {}
var primary_buttons: Dictionary = {}
var page_buttons: Dictionary = {}
var nav: VBoxContainer
var content_title: Label
var content_hint: Label
var breadcrumb: Label
var body: BoxContainer
var sidebar: PanelContainer
var brand: Label
var outer: MarginContainer
var settings_button: Button
var page_content: VBoxContainer
var pages
var battle_screen
const Pages = preload("res://scripts/menu_pages.gd")
const Battle = preload("res://scenes/battle/battle_screen.tscn")

func _ready() -> void:
	get_tree().auto_accept_quit = false
	get_window().size_changed.connect(_update_scale)
	_update_scale()
	_build_theme()
	_build_shell()
	pages = Pages.new(self)
	show_section("lobby")
	resized.connect(_adapt_layout)
	_adapt_layout()
	if "--battle-benchmark" in OS.get_cmdline_user_args():
		outer.hide()
		add_child(load("res://scripts/debug/battle_benchmark.gd").new())

func _style(background: String, border: String) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(background)
	style.border_color = Color(border)
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style

func _build_theme() -> void:
	var ui_theme := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei", "Noto Sans CJK SC", "Noto Sans SC", "sans-serif"])
	ui_theme.default_font = font
	ui_theme.default_font_size = 14
	ui_theme.set_color("font_color", "Label", Color("e6f2fa"))
	ui_theme.set_color("font_color", "Button", Color("e6f2fa"))
	ui_theme.set_color("font_disabled_color", "Button", Color("718694"))
	ui_theme.set_stylebox("normal", "Button", _style("203945", "4c7183"))
	ui_theme.set_stylebox("hover", "Button", _style("29495b", "66c8e9"))
	ui_theme.set_stylebox("pressed", "Button", _style("104e68", "66c8e9"))
	ui_theme.set_stylebox("hover_pressed", "Button", _style("155d78", "8bdfff"))
	ui_theme.set_stylebox("disabled", "Button", _style("18222c", "30404d"))
	var focus := _style("00000000", "b5eaff")
	focus.set_border_width_all(2)
	ui_theme.set_stylebox("focus", "Button", focus)
	ui_theme.set_stylebox("panel", "PanelContainer", _style("102733", "426779"))
	ui_theme.set_constant("separation", "VBoxContainer", 6)
	ui_theme.set_constant("separation", "HBoxContainer", 8)
	var track := StyleBoxFlat.new(); track.bg_color = Color(0.02, 0.04, 0.06, 0.85)
	var fill := StyleBoxFlat.new(); fill.bg_color = Color.WHITE
	ui_theme.set_stylebox("background", "ProgressBar", track)
	ui_theme.set_stylebox("fill", "ProgressBar", fill)
	theme = ui_theme

func _label(value: String, font_size: int = 18) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	return label

func _button(value: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = value
	button.custom_minimum_size.y = 52
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	return button

func _build_shell() -> void:
	nav = find_child("Nav", true, false)
	content_title = find_child("ContentTitle", true, false)
	content_hint = find_child("ContentHint", true, false)
	breadcrumb = find_child("Breadcrumb", true, false)
	body = find_child("Body", true, false)
	sidebar = find_child("Sidebar", true, false)
	brand = find_child("Brand", true, false)
	outer = find_child("Outer", true, false)
	settings_button = find_child("SettingsButton", true, false)
	page_content = find_child("PageContent", true, false)
	settings_button.pressed.connect(open_settings)
	var identity = find_child("PilotName", true, false)
	identity.text = Session.pilot_name
	identity.text_changed.connect(func(value): Session.pilot_name = value; Session.save_profile())
	for id in ["lobby", "base", "contact", "catalog"]:
		var button = find_child("Primary_" + id, true, false)
		primary_buttons[id] = button
		button.pressed.connect(func(): show_section(id))

func show_section(id: String) -> void:
	if not SECTIONS.has(id):
		return
	current_section = id
	for key in primary_buttons:
		primary_buttons[key].set_pressed_no_signal(key == id)
	settings_button.set_pressed_no_signal(id == "settings")
	for child in nav.get_children():
		nav.remove_child(child)
		child.queue_free()
	page_buttons.clear()
	for entry in SECTIONS[id].pages:
		var page_id: String = entry[0]
		var button := _button(entry[1], func(): show_page(page_id))
		button.toggle_mode = true
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		nav.add_child(button)
		page_buttons[page_id] = button
	show_page(remembered_pages.get(id, SECTIONS[id].pages[0][0]))

func show_page(id: String) -> void:
	if not page_buttons.has(id):
		return
	current_page = id
	remembered_pages[current_section] = id
	for key in page_buttons:
		page_buttons[key].set_pressed_no_signal(key == id)
	content_title.text = page_buttons[id].text
	breadcrumb.text = SECTIONS[current_section].title + "  /  " + content_title.text
	if pages != null:
		pages.show_page(id)

func _adapt_layout() -> void:
	var narrow := size.x < 700
	body.vertical = narrow
	sidebar.custom_minimum_size = Vector2(0, 144) if narrow else Vector2(140, 0)
	sidebar.size_flags_vertical = Control.SIZE_FILL if narrow else Control.SIZE_EXPAND_FILL
	brand.add_theme_font_size_override("font_size", 18 if narrow else 22)
	for edge in ["left", "right", "top", "bottom"]:
		outer.add_theme_constant_override("margin_" + edge, 6 if narrow else 8)
	# Respect display cutouts when running on an Android device.
	if OS.has_feature("android"):
		var safe := DisplayServer.get_display_safe_area()
		var screen := DisplayServer.screen_get_size()
		var scale_factor := size / Vector2(screen)
		outer.add_theme_constant_override("margin_left", maxi(12, int(safe.position.x * scale_factor.x)))
		outer.add_theme_constant_override("margin_top", maxi(12, int(safe.position.y * scale_factor.y)))
		outer.add_theme_constant_override("margin_right", maxi(12, int((screen.x - safe.end.x) * scale_factor.x)))
		outer.add_theme_constant_override("margin_bottom", maxi(12, int((screen.y - safe.end.y) * scale_factor.y)))

func _unhandled_key_input(event: InputEvent) -> void:
	if is_instance_valid(battle_screen):
		return
	if event.is_action_pressed("ui_cancel"):
		show_section("lobby")
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and not is_instance_valid(battle_screen):
		show_section("lobby")
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		get_tree().quit()

func _update_scale() -> void:
	if is_instance_valid(battle_screen):
		get_window().content_scale_size = Vector2i(1280, 720)
		return
	var window_size := get_window().size
	var target: Vector2i
	if window_size.x < window_size.y:
		target = Vector2i(1280, 2134)
	elif OS.has_feature("android"):
		target = Vector2i(1280, 720)
	else:
		target = Vector2i(1280, 720)
	if get_window().content_scale_size != target:
		get_window().content_scale_size = target

func start_battle() -> void:
	if not Session.can_start() or is_instance_valid(battle_screen):
		return
	outer.hide()
	GameAudio.play_music("battle")
	battle_screen = Battle.instantiate()
	battle_screen.theme = theme
	battle_screen.returned.connect(func():
		battle_screen = null
		outer.show()
		GameAudio.stop_battle()
		_update_scale()
		show_section("lobby")
		show_page("room"))
	get_window().content_scale_size = Vector2i(1280, 720)
	add_child(battle_screen)

func open_settings() -> void:
	var panel = load("res://scenes/shared/settings.tscn").instantiate()
	panel.theme = theme
	add_child(panel)
