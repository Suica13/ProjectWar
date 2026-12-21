extends VBoxContainer
signal developed
const Tech = preload("res://scripts/core/technology.gd")
const W = preload("res://scripts/ui/menu_widgets.gd")
const Role = preload("res://scripts/ui/role_badge.gd")
var faction := "EFSF"
var balance: Label
var canvas
var faction_buttons: Dictionary = {}
var project_buttons: Dictionary = {}
var raw_units: Dictionary = {}
var detail_dialog: AcceptDialog
var amount_dialog: ConfirmationDialog
var status: Label
func _ready() -> void:
	for item in JSON.parse_string(FileAccess.get_file_as_string("res://data/catalog.json")).units: raw_units[item.id] = item
	raw_units.merge(Tech.data().get("reserved_units", {}))
	var header := PanelContainer.new(); header.add_theme_stylebox_override("panel", W.style("204451", "426778")); add_child(header)
	var row := HBoxContainer.new(); header.add_child(row); row.add_child(_label("技术开发", 20))
	balance = _label("", 18); balance.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; row.add_child(balance)
	var tabs := HBoxContainer.new(); tabs.name = "Factions"; add_child(tabs)
	for key in Tech.data().factions:
		var button := Button.new(); button.text = str(Tech.data().factions[key]); button.size_flags_horizontal = Control.SIZE_EXPAND_FILL; button.toggle_mode = true; button.custom_minimum_size.y = 38; tabs.add_child(button); faction_buttons[key] = button
		button.pressed.connect(func(): faction = key; refresh())
	var era := OptionButton.new(); era.add_item("UC0079"); era.custom_minimum_size.x = 130; tabs.add_child(era)
	var frame := PanelContainer.new(); frame.size_flags_vertical = Control.SIZE_EXPAND_FILL; frame.add_theme_stylebox_override("panel", W.style("0b222c", "426778")); add_child(frame)
	var scroll := ScrollContainer.new(); scroll.name = "RoutesScroll"; scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS; scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO; frame.add_child(scroll)
	canvas = preload("res://scripts/ui/technology_routes.gd").new(); canvas.custom_minimum_size = Vector2(990, 435); scroll.add_child(canvas)
	var footer := HBoxContainer.new(); add_child(footer)
	status = _label("已开发   ·   可研发   ·   条件未满足", 12); footer.add_child(status)
	if OS.has_feature("editor"):
		var debug := Button.new(); debug.name = "AddTestPoints"; debug.text = "补充测试科技点"; footer.add_child(debug); debug.pressed.connect(func(): open_amount("", true))
	refresh()
func _label(text: String, font_size: int = 14) -> Label:
	var label := Label.new(); label.text = text; label.size_flags_horizontal = Control.SIZE_EXPAND_FILL; label.add_theme_font_size_override("font_size", font_size); return label
func refresh() -> void:
	balance.text = "可用科技点  %s" % int(Session.technology.points.get(faction, 0))
	for key in faction_buttons: faction_buttons[key].button_pressed = key == faction
	for child in canvas.get_children(): canvas.remove_child(child); child.queue_free()
	project_buttons.clear(); canvas.projects = Tech.data().projects.filter(func(item): return item.faction == faction); canvas.queue_redraw()
	canvas.custom_minimum_size = Vector2(990, 435)
	for item in canvas.projects:
		canvas.custom_minimum_size = canvas.custom_minimum_size.max(Vector2(item.position[0],item.position[1]) + Vector2(245,150))
		var complete := Tech.completed(Session.technology, item.id)
		var prerequisites := true
		for parent in item.requires:
			if not Tech.completed(Session.technology, parent): prerequisites = false
		var ready := Tech.can_develop(Session.technology, item.id, Session.hangar_units)
		var condition_missing := false
		for requirement in Tech.requirements(Session.technology, item.id, Session.hangar_units):
			if requirement.group == "condition" and requirement.have < requirement.need: condition_missing = true
		var state_text := "已开发" if complete else "前置科技未完成" if not prerequisites else "额外条件未满足" if condition_missing else "可研发" if ready else "资源不足"
		var button := Button.new(); button.position = Vector2(item.position[0], item.position[1]); button.size = Vector2(225,130)
		button.set_meta("development_state", state_text)
		var border := "71bc9b" if complete else "66aabd" if ready else "9a7b45" if prerequisites else "435e6b"
		for style in ["normal", "hover", "pressed", "focus"]: button.add_theme_stylebox_override(style, W.style("19413b" if complete else "123440", border))
		button.tooltip_text = str(item.name) + " · " + state_text; canvas.add_child(button); project_buttons[item.id] = button
		var margin := MarginContainer.new(); button.add_child(margin); margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		for edge in ["left","right","top","bottom"]: margin.add_theme_constant_override("margin_" + edge, 6)
		var column := VBoxContainer.new(); column.add_theme_constant_override("separation", 4); margin.add_child(column)
		var title_frame := PanelContainer.new(); var title_skin = W.style("204451", "204451"); title_skin.content_margin_top = 2; title_skin.content_margin_bottom = 2; title_frame.add_theme_stylebox_override("panel", title_skin); column.add_child(title_frame)
		var heading := HBoxContainer.new(); title_frame.add_child(heading)
		var title := _label(str(item.name), 13); title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; heading.add_child(title)
		if complete:
			var badge := _label("已开发", 10); badge.size_flags_horizontal = Control.SIZE_FILL; badge.modulate = Color("9ee6c0"); heading.add_child(badge)
		var body := HBoxContainer.new(); body.size_flags_vertical = Control.SIZE_EXPAND_FILL; column.add_child(body)
		var emblem = preload("res://scripts/ui/technology_emblem.gd").new(); emblem.kind = str(item.get("emblem", "production")); emblem.icon_path = str(item.get("icon", "")); emblem.custom_minimum_size = Vector2(52,52); emblem.size_flags_vertical = Control.SIZE_SHRINK_CENTER; body.add_child(emblem)
		var description := _label(str(item.get("description", "")), 11); description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; description.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; body.add_child(description)
		var costs := PanelContainer.new(); costs.name = "Costs"; var skin = W.style("092630", "365c69"); skin.content_margin_left = 4; skin.content_margin_right = 4; skin.content_margin_top = 3; skin.content_margin_bottom = 3; costs.add_theme_stylebox_override("panel", skin); column.add_child(costs)
		var prices := HBoxContainer.new(); costs.add_child(prices)
		for value in [["科技", int(item.cost)], ["○", int(item.get("costs", {}).get("credits", 0))], ["□", int(item.get("costs", {}).get("materials", 0))]]:
			var price := _label("%s %d" % value, 10); price.modulate = Color("ffcf79") if value[0] != "□" else Color("b4d0dc"); prices.add_child(price)
		var state_icon := _label("✓" if complete or ready else "!", 16); state_icon.size_flags_horizontal = Control.SIZE_FILL; state_icon.modulate = Color("9ee6c0") if complete or ready else Color("efb55e"); prices.add_child(state_icon)
		_ignore_mouse(margin)
		if not complete and not prerequisites:
			var shade := ColorRect.new(); shade.name = "LockedOverlay"; shade.color = Color(0.01,0.06,0.08,0.8); button.add_child(shade); shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			var center := VBoxContainer.new(); shade.add_child(center); center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); center.alignment = BoxContainer.ALIGNMENT_CENTER
			var lock := preload("res://scripts/ui/technology_emblem.gd").new(); lock.kind = "lock"; lock.custom_minimum_size = Vector2(38,38); lock.size_flags_horizontal = Control.SIZE_SHRINK_CENTER; center.add_child(lock)
			var reason := _label("前置科技未完成", 12); reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; center.add_child(reason); _ignore_mouse(shade)
		button.pressed.connect(func(): open_project(str(item.id)))
func _ignore_mouse(node: Node) -> void:
	if node is Control: node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children(): _ignore_mouse(child)
func _frame(parent: Node, title: String) -> VBoxContainer:
	var panel := PanelContainer.new(); panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL; panel.add_theme_stylebox_override("panel", W.style("102e39", "426778")); parent.add_child(panel)
	var column := VBoxContainer.new(); panel.add_child(column)
	if not title.is_empty():
		var heading := _label(title, 13); heading.modulate = Color("b6dfeb"); column.add_child(heading)
	return column
func _requirement_row(parent: Node, row: Dictionary):
	var line := HBoxContainer.new(); parent.add_child(line)
	var title := _label(row.name, 12); title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS; title.tooltip_text = row.name; line.add_child(title)
	var value := _label("%d / %d  %s" % [row.have, row.need, "✓" if row.have >= row.need else "×"], 12)
	value.size_flags_horizontal = Control.SIZE_FILL; value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; value.modulate = Color("98d4b4") if row.have >= row.need else Color("eea28e"); line.add_child(value)
func open_project(id: String) -> void:
	var item := Tech.project(id)
	if item.is_empty(): return
	Session.ensure_hangar()
	if is_instance_valid(detail_dialog): detail_dialog.hide(); detail_dialog.queue_free()
	detail_dialog = AcceptDialog.new(); detail_dialog.name = "ProjectDetails"; detail_dialog.title = "科技开发  ·  %s / %s" % [item.era, item.faction]; detail_dialog.min_size = Vector2i(740,420); add_child(detail_dialog)
	var dialog := detail_dialog
	var overlay := CanvasLayer.new(); overlay.name = "ResearchBackdrop"; overlay.layer = 90; add_child(overlay)
	var shade := ColorRect.new(); shade.color = Color(0,0,0,0.62); shade.mouse_filter = Control.MOUSE_FILTER_STOP; overlay.add_child(shade); shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dialog.visibility_changed.connect(func(): overlay.visible = dialog.visible)
	dialog.tree_exiting.connect(overlay.queue_free)
	_style_dialog(dialog); dialog.get_ok_button().hide(); dialog.canceled.connect(dialog.queue_free)
	var column := VBoxContainer.new(); dialog.add_child(column)
	var body := HBoxContainer.new(); body.size_flags_vertical = Control.SIZE_EXPAND_FILL; column.add_child(body)
	var left := VBoxContainer.new(); left.custom_minimum_size.x = 255; body.add_child(left)
	var overview := _frame(left, "")
	var heading := HBoxContainer.new(); overview.add_child(heading)
	var project_icon = preload("res://scripts/ui/technology_emblem.gd").new(); project_icon.kind = str(item.get("emblem","production")); project_icon.icon_path = str(item.get("icon","")); project_icon.custom_minimum_size = Vector2(58,58); project_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER; heading.add_child(project_icon)
	var summary := VBoxContainer.new(); summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL; heading.add_child(summary)
	var name_label := _label(str(item.name), 17); name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; summary.add_child(name_label)
	summary.add_child(_label(str(item.era) + " / " + str(item.faction), 11)); summary.add_child(_label("科技项目", 11))
	var description := _label(str(item.get("description", "")), 11); description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; overview.add_child(description)
	var requirements := Tech.requirements(Session.technology, id, Session.hangar_units)
	for group in [["cost", "研发消耗                     持有 / 需求"], ["prerequisite", "前置科技"], ["condition", "额外条件"]]:
		var rows := _frame(left, group[1]); var count := 0
		for requirement in requirements:
			if requirement.group == group[0]: _requirement_row(rows, requirement); count += 1
		if count == 0: rows.add_child(_label("无额外要求", 12))
	var results := _frame(body, "开发成果                         %d 种单位" % item.units.size())
	results.get_parent().size_flags_stretch_ratio = 1.8
	var scroll := ScrollContainer.new(); scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL; scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; results.add_child(scroll)
	var grid := GridContainer.new(); grid.name = "Results"; grid.columns = 2; grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL; scroll.add_child(grid)
	for unit in item.units: _result_card(grid, str(unit))
	var footer := HBoxContainer.new(); column.add_child(footer)
	var ready := Tech.can_develop(Session.technology, id, Session.hangar_units)
	var hint := _label("✓ 已开发" if Tech.completed(Session.technology, id) else "✓ 满足全部研发条件" if ready else "研发条件尚未满足", 12); hint.name = "RequirementStatus"; footer.add_child(hint)
	var develop := Button.new(); develop.name = "Develop"; develop.text = "研发"; develop.custom_minimum_size = Vector2(140,30); develop.disabled = not ready; footer.add_child(develop)
	develop.pressed.connect(func():
		var result: Dictionary = Session.develop_technology(id)
		if not result.ok: hint.text = str(result.message); develop.disabled = not Tech.can_develop(Session.technology, id, Session.hangar_units); return
		developed.emit()
		refresh(); open_project(id))
	var close := Button.new(); close.name = "ClosePanel"; close.text = "关闭"; close.custom_minimum_size.x = 80; footer.add_child(close); close.pressed.connect(dialog.queue_free)
	var target := Vector2i(minf(960, get_viewport_rect().size.x - 40), minf(520, get_viewport_rect().size.y - 60))
	dialog.popup_centered(target); dialog.set_deferred("size", target); dialog.set_deferred("position", Vector2i((get_viewport_rect().size - Vector2(target)) * 0.5))
func _result_card(parent: Node, id: String):
	var entry: Dictionary = Catalog.index.get(id, raw_units.get(id, {}))
	if not Catalog.index.has(id) or entry.get("wip", false):
		var frame := PanelContainer.new()
		frame.add_theme_stylebox_override("panel", W.style("102936", "425e69"))
		frame.custom_minimum_size.y = 84
		frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		parent.add_child(frame)
		var row := HBoxContainer.new()
		frame.add_child(row)
		var icon := str(entry.get("icon", ""))
		if not icon.is_empty() and ResourceLoader.exists(icon):
			row.add_child(W.unit_icon(icon, Vector2(52,52)))
		var info := VBoxContainer.new()
		info.alignment = BoxContainer.ALIGNMENT_CENTER
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		var title := _label(str(entry.get("name", id)), 13)
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title.tooltip_text = id
		info.add_child(title)
		var note := _label("预留机体", 11)
		note.modulate = Color("8eb0c0")
		info.add_child(note)
		return
	var card = preload("res://scripts/ui/inventory_unit_card.gd").new()
	card.show_pilot = false; card.configuration = Session.default_config(id); card.mouse_filter = Control.MOUSE_FILTER_IGNORE; card.focus_mode = Control.FOCUS_NONE
	parent.add_child(card)
func open_amount(_project_id: String, debug := false) -> void:
	if not debug or not OS.has_feature("editor"): return
	var target_faction := faction
	amount_dialog = ConfirmationDialog.new(); amount_dialog.title = "补充测试科技点"; amount_dialog.dialog_hide_on_ok = false; add_child(amount_dialog)
	var dialog := amount_dialog; _style_dialog(dialog)
	var input := LineEdit.new(); input.name = "Amount"; input.placeholder_text = "输入整数点数（1～1000000）"; dialog.add_child(input)
	input.text_changed.connect(func(value): dialog.get_ok_button().disabled = not value.is_valid_int() or value.to_int() <= 0 or value.to_int() > 1000000)
	dialog.get_ok_button().disabled = true
	dialog.confirmed.connect(func():
		if not input.text.is_valid_int() or input.text.to_int() <= 0 or input.text.to_int() > 1000000: return
		if not Session.award_technology_points(target_faction, input.text.to_int()): input.tooltip_text = Session.save_error; return
		dialog.queue_free(); refresh())
	dialog.canceled.connect(dialog.queue_free); dialog.popup_centered(Vector2i(400,100))

func _style_dialog(dialog: Window) -> void:
	var skin: Theme = preload("res://assets/ui/themes/project_war.tres").duplicate()
	skin.set_stylebox("panel", "AcceptDialog", W.style("12313e", "527e8f"))
	var border = W.style("204451", "527e8f"); border.content_margin_top = 30; border.expand_margin_top = 30
	skin.set_stylebox("embedded_border", "Window", border); dialog.theme = skin
