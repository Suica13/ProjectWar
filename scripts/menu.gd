@tool
extends Control

@export_enum("lobby", "create_battle", "server_browser", "room_browser", "room", "formation", "customize", "development", "facilities", "catalog", "weapons", "dorm", "warehouse", "tasks", "procurement") var editor_page := "formation":
	set(value):
		editor_page = value
		if Engine.is_editor_hint() and is_inside_tree(): call_deferred("_preview_page")
@export var editor_canvas_size := Vector2(1280, 720):
	set(value):
		editor_canvas_size = value
		if Engine.is_editor_hint() and is_inside_tree(): size = value
var editor_preview: Control

const SECTIONS = {
	"lobby": {"title": "大厅", "en": "BATTLE LOBBY", "pages": [["lobby", "作战大厅"], ["room", "当前房间"]]},
	"base": {"title": "基地", "en": "BASE FACILITIES", "pages": [["facilities", "设施"], ["formation", "编组"], ["customize", "整备"], ["development", "开发"], ["dorm", "宿舍"], ["warehouse", "仓库"]]},
	"contact": {"title": "联络", "en": "CONTACT CENTER", "pages": [["tasks", "任务"], ["procurement", "采购"]]},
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
var authored_margins := Vector4(8,8,8,8)
var authored_sidebar_minimum := Vector2(140,0)
var authored_brand_font := 22
@export var compact_breakpoint := 700.0
var battle_screen
const Pages = preload("res://scripts/menu_pages.gd")
const Battle = preload("res://scenes/battle/battle_screen.tscn")

func _ready() -> void:
	if Engine.is_editor_hint():
		set_deferred("size", editor_canvas_size)
		call_deferred("_preview_page")
		return
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if "--network-smoke" in OS.get_cmdline_user_args() and not get_tree().root.has_meta("network_smoke_running"):
		get_tree().root.set_meta("network_smoke_running",true)
		add_child(load("res://scripts/debug/network_smoke.gd").new()); return
	if "--release-smoke" in OS.get_cmdline_user_args():
		add_child(load("res://scripts/debug/release_smoke.gd").new()); return
	LobbyClient.battle_started.connect(start_online_battle)
	get_tree().auto_accept_quit = false
	get_window().size_changed.connect(_update_scale)
	_update_scale()
	_build_theme()
	_build_shell()
	Session.task_rewards_granted.connect(_refresh_balances)
	pages = Pages.new(self)
	show_section("lobby")
	if "--battle-benchmark" not in OS.get_cmdline_user_args() and not FileAccess.file_exists(Session.save_path) and DisplayServer.get_name() != "headless":
		call_deferred("_ask_player_id")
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
	if theme == null: theme = preload("res://assets/ui/themes/project_war.tres")

func _label(value: String, font_size: int = 18) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	return label

func _button(value: String, action: Callable) -> Button:
	var button: Button = preload("res://scenes/main_menu/components/navigation_button.tscn").instantiate()
	button.text = value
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
	authored_sidebar_minimum = sidebar.custom_minimum_size
	authored_brand_font = brand.get_theme_font_size("font_size")
	for i in range(4): authored_margins[i] = outer.get_theme_constant("margin_" + ["left","top","right","bottom"][i])
	settings_button.pressed.connect(open_settings)
	var old_resources = find_child("Resources",true,false); old_resources.hide()
	var resources := HBoxContainer.new(); old_resources.get_parent().add_child(resources); old_resources.get_parent().move_child(resources,0)
	for key in ["credits","materials"]:
		var icon := TextureRect.new(); icon.texture = load("res://assets/ui/resources/"+key+".svg"); icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED; icon.custom_minimum_size = Vector2(20,20); resources.add_child(icon)
		var amount := Label.new(); amount.name = "Resource_" + key; amount.text = str(Session.technology.get("resources",{}).get(key,0)); amount.tooltip_text = "资金" if key == "credits" else "物资"; resources.add_child(amount)
	var identity = find_child("PilotName", true, false)
	var avatar: Button = find_child("PilotAvatar", true, false)
	avatar.text = ""
	avatar.icon = preload("res://scripts/ui/avatar_picker.gd").portrait()
	avatar.pressed.connect(func():
		var picker = preload("res://scripts/ui/avatar_picker.gd").new(); add_child(picker)
		picker.selected.connect(func(_path): avatar.icon = preload("res://scripts/ui/avatar_picker.gd").portrait())
		picker.popup_centered())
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

func _refresh_balances() -> void:
	for key in ["credits","materials"]:
		var amount = find_child("Resource_" + key,true,false)
		if amount: amount.text = str(Session.technology.get("resources",{}).get(key,0))

func show_page(id: String) -> void:
	_refresh_balances()
	var online_titles={"create_battle":"创建对战","server_browser":"连接服务器","room_browser":"房间列表","multiplayer_room":"多人房间"}
	if not page_buttons.has(id) and not online_titles.has(id):
		return
	current_page = id
	remembered_pages[current_section] = id
	for key in page_buttons:
		page_buttons[key].set_pressed_no_signal(key == id)
	content_title.text = online_titles[id] if online_titles.has(id) else page_buttons[id].text
	sidebar.visible = not online_titles.has(id)
	breadcrumb.text = SECTIONS[current_section].title + "  /  " + content_title.text
	if pages != null:
		pages.show_page(id)

func _adapt_layout() -> void:
	var narrow := size.x < compact_breakpoint
	body.vertical = narrow
	sidebar.custom_minimum_size = Vector2(0, 144) if narrow else authored_sidebar_minimum
	sidebar.size_flags_vertical = Control.SIZE_FILL if narrow else Control.SIZE_EXPAND_FILL
	brand.add_theme_font_size_override("font_size", 18 if narrow else authored_brand_font)
	var safe := preload("res://scripts/ui/ui_layout.gd").safe_insets(size)
	for index in range(4):
		outer.add_theme_constant_override("margin_" + ["left", "top", "right", "bottom"][index], maxi(int(authored_margins[index]), ceili(safe[index])))

func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint(): return
	if is_instance_valid(battle_screen):
		return
	if event.is_action_pressed("ui_cancel"):
		back_from_page()
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if Engine.is_editor_hint(): return
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and not is_instance_valid(battle_screen):
		if not get_tree().has_group("paint_editors"): back_from_page()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		get_tree().quit()

func _update_scale() -> void:
	preload("res://scripts/ui/ui_layout.gd").configure(get_window())

func start_online_battle() -> void:
	if is_instance_valid(battle_screen):return
	preload("res://scripts/network/online_battle.gd").configure_session()
	_launch_battle()

func start_battle() -> void:
	if LobbyClient.state=="connected" or not Session.can_start() or is_instance_valid(battle_screen):
		return
	_launch_battle()

func _launch_battle() -> void:
	var online_match:=not LobbyClient.battle.is_empty()
	outer.hide()
	outer.process_mode = Node.PROCESS_MODE_DISABLED
	GameAudio.play_music("battle")
	battle_screen = Battle.instantiate()
	battle_screen.theme = theme
	battle_screen.returned.connect(func():
		var main_requested: bool = battle_screen.return_to_main
		battle_screen = null
		outer.show()
		outer.process_mode = Node.PROCESS_MODE_INHERIT
		GameAudio.stop_battle()
		_update_scale()
		show_section("lobby")
		if main_requested:
			Session.room={}; show_page("lobby")
		elif online_match and LobbyClient.state!="connected":
			Session.room={};show_page("server_browser")
		else:show_page("room"))
	_update_scale()
	add_child(battle_screen)

func open_settings() -> void:
	var panel = load("res://scenes/shared/settings.tscn").instantiate()
	panel.theme = theme
	panel.main_menu_requested.connect(func(): panel.close(); show_section("lobby"); show_page("lobby"))
	add_child(panel)

func back_from_page() -> void:
	match current_page:
		"multiplayer_room": LobbyClient.leave_room()
		"room_browser": LobbyClient.disconnect_server();show_page("server_browser")
		"server_browser": LobbyClient.disconnect_server();show_page("create_battle")
		"create_battle": show_page("lobby")
		_: show_section("lobby")

func _ask_player_id() -> void:
	var dialog := AcceptDialog.new();dialog.title="欢迎加入 PROJECT WAR";dialog.dialog_text="请输入玩家 ID";dialog.exclusive=true;dialog.unresizable=true
	var input := LineEdit.new();input.max_length=24;input.placeholder_text="玩家 ID（1–24 字）";input.custom_minimum_size=Vector2(360,42)
	dialog.add_child(input);dialog.register_text_enter(input);add_child(dialog)
	dialog.get_ok_button().text="确认";dialog.get_ok_button().disabled=true
	input.text_changed.connect(func(value):dialog.get_ok_button().disabled=value.strip_edges().is_empty())
	dialog.confirmed.connect(func():
		if input.text.strip_edges().is_empty():dialog.popup_centered();return
		Session.pilot_name=input.text.strip_edges();Session.save_profile();find_child("PilotName",true,false).text=Session.pilot_name;dialog.queue_free();show_page(current_page))
	dialog.canceled.connect(func():dialog.call_deferred("popup_centered"))
	dialog.popup_centered(Vector2i(420,170));input.grab_focus()

# Preview instances are editor-only and deliberately unowned: they are never
# serialized into the shell or connected to Session/network/battle logic.
func _preview_page() -> void:
	if not Engine.is_editor_hint(): return
	if is_instance_valid(editor_preview):
		editor_preview.get_parent().remove_child(editor_preview); editor_preview.queue_free()
	var host = find_child("PageContent", true, false)
	if host == null: return
	var registry = load("res://scripts/ui/menu_page_registry.gd")
	editor_preview = registry.create(editor_page)
	editor_preview.name = "EditorPreview"
	host.add_child(editor_preview)
	find_child("ContentTitle",true,false).text = editor_page
	var navigation = find_child("Nav", true, false)
	for child in navigation.get_children(): navigation.remove_child(child); child.queue_free()
	var section := "lobby"
	for key in SECTIONS:
		for item in SECTIONS[key].pages:
			if item[0] == editor_page: section = key
	for item in SECTIONS[section].pages:
		var button = load("res://scenes/main_menu/components/navigation_button.tscn").instantiate()
		button.text = item[1]; button.button_pressed = item[0] == editor_page
		navigation.add_child(button)
