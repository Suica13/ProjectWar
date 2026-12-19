extends VBoxContainer

const W = preload("res://scripts/ui/menu_widgets.gd")
var room_page
var cards := GridContainer.new()
var map_view := preload("res://scripts/deployment_map.gd").new()
var entry_hint := Label.new()
var launch := Button.new()
var formation_button := Button.new()
var locked := false

func _ready():
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 12)
	add_child(W.label("合约模式  /  作战准备", 24))
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	add_child(body)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.3
	left.add_theme_constant_override("separation", 12)
	body.add_child(left)
	var scroll := ScrollContainer.new()
	scroll.name = "Roster"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 1.5
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(scroll)
	cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards.columns = 2
	cards.add_theme_constant_override("h_separation", 12)
	cards.add_theme_constant_override("v_separation", 10)
	scroll.add_child(cards)
	var chat_frame := PanelContainer.new()
	chat_frame.name = "ChatFrame"
	chat_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chat_frame.add_theme_stylebox_override("panel", W.style("19232e", "435569"))
	left.add_child(chat_frame)
	chat_frame.add_child(preload("res://scenes/shared/room_chat.tscn").instantiate())
	var right := PanelContainer.new()
	right.name = "MapFrame"
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_stylebox_override("panel", W.style("111c28", "526b80"))
	body.add_child(right)
	var map_column := VBoxContainer.new()
	right.add_child(map_column)
	map_column.add_child(W.label("战区地图", 18))
	map_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_view.custom_minimum_size = Vector2(240, 180)
	map_view.briefing = true
	map_view.selection_only = true
	map_view.spawn_choices = [Session.city.expedition.entry0, Session.city.expedition.entry1]
	map_view.base_selected.connect(select_entry)
	map_column.add_child(map_view)
	entry_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	map_column.add_child(entry_hint)
	map_column.add_child(W.label("1  歼灭精英小队     2  占领并守住 30 秒\n3  回收物资 → 3B 提交     4  摧毁敌方基地\n+  米迪亚补给点     撤  全任务完成后开放"))
	var actions := HBoxContainer.new()
	actions.name = "Actions"
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 16)
	add_child(actions)
	actions.add_child(W.button("返回房间", func():
		if room_page.online_mode: LobbyClient.send({"type":"briefing", "open":false})
		else:
			Session.room.briefing = false
			room_page.refresh()))
	formation_button.text = "确认编组"
	formation_button.pressed.connect(func(): room_page.formation_requested.emit())
	actions.add_child(formation_button)
	launch.pressed.connect(confirm)
	actions.add_child(launch)
	for button in actions.get_children(): button.custom_minimum_size = Vector2(140, 42)

func select_entry(index: int):
	if not Session.room.get("is_host", true):
		map_view.selected_base = int(Session.room.get("entry", 0))
		map_view.if_markers_redraw()
		return
	if room_page.online_mode: LobbyClient.send({"type":"briefing", "entry":index})
	else:
		Session.room.entry = index
		refresh()

func confirm():
	if not Session.formation_issues().is_empty(): return
	if room_page.online_mode:
		if Session.room.is_host: LobbyClient.start_battle()
		else: LobbyClient.set_ready(not locked)
	else:
		Session.room.briefing = false
		room_page.start_requested.emit()

func refresh():
	var online: bool = room_page.online_mode
	var host: bool = Session.room.get("is_host", true)
	locked = online and Session.room.ready
	var members: Array = LobbyClient.room.members if online else [{"id":LobbyClient.peer_id, "name":Session.pilot_name}]
	var issues: Array = Session.formation_issues()
	launch.text = "开始游戏" if host else ("取消准备" if locked else "准备")
	launch.disabled = not issues.is_empty() or host and members.any(func(m): return int(m.id) != LobbyClient.peer_id and not m.get("ready", false))
	launch.tooltip_text = " / ".join(issues) if not issues.is_empty() else "所有成员准备后出击"
	formation_button.disabled = locked
	formation_button.tooltip_text = "请先取消准备再修改编组" if locked else "打开编组界面"
	map_view.selected_base = int(Session.room.get("entry", 0))
	map_view.if_markers_redraw()
	entry_hint.text = "出生地：入口 %s · %s" % ["A" if map_view.selected_base == 0 else "B", "点击地图入口选择" if host else "由房主选择"]
	W.clear(cards)
	for member in members: _add_member(member, online)

func _add_member(member: Dictionary, online: bool):
	var local: bool = int(member.id) == LobbyClient.peer_id
	var slots: Array = Session.formation if local else member.get("formation", [])
	var legality: Dictionary = Session.formation_eligibility(slots, Session.room, int(member.get("team", 0)))
	var limit := int(Session.room.get("formation_cost_limit", 0))
	var count := slots.filter(func(slot): return slot.get("enabled", false)).size()
	var ready: bool = online and member.get("ready", false)
	var card := PanelContainer.new()
	card.name = "PlayerCard"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var outer_style = W.style("19392d" if ready else "102b36", "65efa3" if ready else "294956")
	outer_style.set_corner_radius_all(16)
	outer_style.set_border_width_all(2 if ready else 1)
	if ready:
		outer_style.shadow_color = Color(0.25, 1.0, 0.55, 0.22)
		outer_style.shadow_size = 3
	card.add_theme_stylebox_override("panel", outer_style)
	cards.add_child(card)
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)
	var avatar = W.icon("", Vector2(44, 44))
	avatar.name = "PlayerAvatar"
	avatar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	avatar.texture = preload("res://scripts/ui/avatar_picker.gd").portrait() if local else LobbyClient.room_portrait(str(member.get("portrait", "")))
	row.add_child(avatar)
	var panel := PanelContainer.new()
	panel.name = "FormationFrame"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style = W.style("1b252f", "526575")
	style.set_corner_radius_all(8)
	style.set_border_width_all(1)
	style.content_margin_left = 6
	style.content_margin_right = 6
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	panel.add_theme_stylebox_override("panel", style)
	panel.tooltip_text = "已准备" if ready else "待确认"
	row.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	panel.add_child(column)
	var player_name := Label.new()
	player_name.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	player_name.text = str(member.name)
	player_name.tooltip_text = str(member.name)
	player_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	player_name.add_theme_font_size_override("font_size", 14)
	player_name.add_theme_color_override("font_color", Color("ffd477"))
	column.add_child(player_name)
	var summary := Label.new()
	summary.text = "COST %d / %s · %d / 4" % [int(legality.total), str(limit) if limit > 0 else "不限", count]
	summary.tooltip_text = "编组 " + summary.text
	summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	summary.add_theme_font_size_override("font_size", 12)
	if legality.over_budget: summary.add_theme_color_override("font_color", Color("ff8e99"))
	column.add_child(summary)
	var icons := HBoxContainer.new()
	icons.name = "Units"
	icons.add_theme_constant_override("separation", 4)
	column.add_child(icons)
	for index in range(4):
		var config: Dictionary = slots[index] if index < slots.size() else {}
		var frame := PanelContainer.new()
		var slot_style = W.style("111b24", "758391")
		slot_style.content_margin_left = 1
		slot_style.content_margin_right = 1
		slot_style.content_margin_top = 1
		slot_style.content_margin_bottom = 1
		frame.add_theme_stylebox_override("panel", slot_style)
		icons.add_child(frame)
		var enabled: bool = config.get("enabled", false) and Catalog.index.has(config.get("unit", ""))
		frame.add_child(W.unit_icon(Catalog.index[config.unit].icon if enabled else "", Vector2(40, 40)))
		frame.tooltip_text = Catalog.index[config.unit].name if enabled else "空槽"
