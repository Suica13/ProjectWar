extends PanelContainer
signal customize_requested
signal replace_requested
signal kit_requested
signal remove_requested
const W = preload("res://scripts/ui/menu_widgets.gd")
var mode := "formation"
var preview
var unit_name: Label
var metadata: HBoxContainer
var inventory_number: Label
var role
var terrain_labels: Array[Label] = []
var cooldown: Label
var cost: Label
var kit: Button
var pilot_name: Label
var customize: Button
var replace: Button
var reasons: Label
var invalid_overlay: ColorRect
func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_stylebox_override("panel", W.style("122d39", "477b8d"))
	var column := VBoxContainer.new(); column.name = "Column"; add_child(column)
	column.add_theme_constant_override("separation", 5)
	var heading := HBoxContainer.new()
	if mode == "formation":
		var header := PanelContainer.new(); header.add_theme_stylebox_override("panel", W.style("204451", "204451")); column.add_child(header); header.add_child(heading)
	else: column.add_child(heading)
	inventory_number = _label("", 11); inventory_number.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING; heading.add_child(inventory_number)
	role = preload("res://scripts/ui/role_badge.gd").new(); role.custom_minimum_size = Vector2(22, 22); heading.add_child(role)
	unit_name = _label("", 16); unit_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL; heading.add_child(unit_name)
	metadata = HBoxContainer.new(); heading.add_child(metadata)
	if mode == "formation":
		_build_formation(column)
		var empty := VBoxContainer.new(); empty.name = "Empty"; empty.size_flags_vertical = Control.SIZE_EXPAND_FILL; column.add_child(empty)
		var title := _label("空编组槽位", 20); title.size_flags_vertical = Control.SIZE_EXPAND_FILL; title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; empty.add_child(title)
		var choose := Button.new(); choose.text = "+ 选择单位"; choose.custom_minimum_size.y = 40; empty.add_child(choose); choose.pressed.connect(func(): replace_requested.emit())
		empty.hide()
		return
	var body := VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL; column.add_child(body)
	var left := VBoxContainer.new(); left.size_flags_horizontal = Control.SIZE_EXPAND_FILL; left.size_flags_vertical = Control.SIZE_EXPAND_FILL; body.add_child(left)
	preview = preload("res://scripts/ui/unit_preview.gd").new()
	preview.custom_minimum_size = Vector2(120, 72)
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL; preview.size_flags_vertical = Control.SIZE_EXPAND_FILL; left.add_child(preview)
	cost = _label("", 13); left.add_child(cost)
	kit = preload("res://scripts/ui/kit_badge.gd").new(); kit.read_only = mode != "formation"; kit.name = "Kit"; kit.custom_minimum_size.y = 27; kit.add_theme_font_size_override("font_size", 13); kit.clip_text = true
	kit.pressed.connect(func(): kit_requested.emit()); left.add_child(kit)
	var right = HBoxContainer.new() if mode == "hangar" else VBoxContainer.new(); right.size_flags_horizontal = Control.SIZE_EXPAND_FILL; right.size_flags_stretch_ratio = 0.72; body.add_child(right)
	if mode != "simple":
		var pilot := HBoxContainer.new(); right.add_child(pilot)
		pilot.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pilot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var portrait := TextureRect.new(); portrait.texture = preload("res://scripts/ui/avatar_picker.gd").portrait()
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.custom_minimum_size = Vector2(38, 32); portrait.size_flags_vertical = Control.SIZE_EXPAND_FILL; pilot.add_child(portrait)
		pilot_name = _label(Session.pilot_name, 14); pilot_name.name = "PilotName"; pilot_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL; pilot.add_child(pilot_name)
		customize = Button.new(); customize.text = "整备"; customize.custom_minimum_size = Vector2(66, 32); right.add_child(customize)
		customize.pressed.connect(func(): customize_requested.emit())
	if mode != "hangar":
		replace = Button.new(); replace.text = "选择"; replace.custom_minimum_size.y = 32; right.add_child(replace)
		replace.pressed.connect(func(): replace_requested.emit())
	_add_invalid_overlay()
func _build_formation(column: VBoxContainer) -> void:
	var body := HBoxContainer.new(); body.name = "Body"; body.add_theme_constant_override("separation", 8)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL; column.add_child(body)
	var left := VBoxContainer.new(); left.name = "Unit"; left.size_flags_horizontal = Control.SIZE_EXPAND_FILL; body.add_child(left)
	preview = preload("res://scripts/ui/unit_preview.gd").new(); preview.show_terrain_badges = false; preview.custom_minimum_size = Vector2(100, 90)
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL; preview.size_flags_vertical = Control.SIZE_EXPAND_FILL; left.add_child(preview)
	var costs := _frame(left, "CostAndCooldown"); var cost_row := HBoxContainer.new(); costs.add_child(cost_row)
	cost = W.value_tag(cost_row, "COST —", "COST", 13)
	cost.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cooldown = W.value_tag(cost_row, "CD —", "CD", 13)
	cooldown.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var mastery := _frame(left, "Mastery")
	var mastery_heading := HBoxContainer.new(); mastery.add_child(mastery_heading)
	var mastery_title := _label("机体练度", 12); mastery_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL; mastery_heading.add_child(mastery_title)
	var reserved := _label("Lv.1", 11); reserved.name = "MasteryLevel"; reserved.custom_minimum_size.x = 30; reserved.modulate = Color("82adc0"); mastery_heading.add_child(reserved)
	var progress := ProgressBar.new(); progress.name = "MasteryProgress"; progress.show_percentage = false; progress.value = 0; progress.custom_minimum_size.y = 20
	progress.tooltip_text = "机体型号共享练度"; progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mastery.add_child(progress)
	var experience := _label("0 / 2000 EXP", 12); experience.name = "MasteryText"; experience.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; experience.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; experience.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); progress.add_child(experience)
	W.mastery_style(progress,experience)
	var right := _frame(body, "Configuration")
	var terrains := HBoxContainer.new(); terrains.name = "Terrain"; right.add_child(terrains)
	for i in range(2):
		var badge := PanelContainer.new(); badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL; badge.custom_minimum_size.y = 21; terrains.add_child(badge)
		var color := "8e6340" if i == 0 else "74516f"; var style := StyleBoxFlat.new(); style.bg_color = Color(color); badge.add_theme_stylebox_override("panel", style)
		var title := _label("地面" if i == 0 else "宇宙", 12); title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; badge.add_child(title); terrain_labels.append(title)
	kit = preload("res://scripts/ui/kit_badge.gd").new(); kit.name = "Kit"; kit.font_size = 12; kit.alignment = HORIZONTAL_ALIGNMENT_LEFT
	right.add_child(kit); kit.pressed.connect(func(): kit_requested.emit())
	var arrow := _label("⌄", 14); arrow.custom_minimum_size.x = 20; arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	kit.add_child(arrow); arrow.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE); arrow.offset_left = -20
	var kit_style = kit.get_theme_stylebox("normal").duplicate(); kit_style.content_margin_right = 25; kit.add_theme_stylebox_override("normal", kit_style)
	right.add_child(_section_label("零件配置"))
	var parts := HBoxContainer.new(); parts.name = "Parts"; parts.size_flags_vertical = Control.SIZE_EXPAND_FILL; right.add_child(parts)
	for i in range(4):
		var part := PanelContainer.new(); part.name = "Part%d" % i; part.size_flags_horizontal = Control.SIZE_EXPAND_FILL; part.custom_minimum_size = Vector2(20, 36)
		part.tooltip_text = "零件槽 %d · 预留" % (i + 1); part.add_theme_stylebox_override("panel", W.style("102f3a", "416373")); parts.add_child(part)
		var icon := _label("+", 17); icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; icon.modulate = Color("6b8d9b"); part.add_child(icon)
	var pilot := _frame(right, "Pilot"); var pilot_row := HBoxContainer.new(); pilot.add_child(pilot_row)
	var portrait := TextureRect.new(); portrait.texture = preload("res://scripts/ui/avatar_picker.gd").portrait()
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.custom_minimum_size = Vector2(32, 32); pilot_row.add_child(portrait)
	var pilot_info := VBoxContainer.new(); pilot_info.name = "PilotInformation"; pilot_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL; pilot_info.add_theme_constant_override("separation", 0); pilot_row.add_child(pilot_info)
	pilot_info.add_child(_section_label("驾驶员"))
	pilot_name = _label(Session.pilot_name, 13); pilot_name.name = "PilotName"; pilot_info.add_child(pilot_name)
	var chevron := _label("›", 16); chevron.custom_minimum_size.x = 12; chevron.modulate = Color("6b8d9b"); pilot_row.add_child(chevron)
	pilot.get_parent().tooltip_text = "驾驶员信息展示区域，详细信息功能预留"
	var actions := HBoxContainer.new(); actions.name = "Actions"; right.add_child(actions)
	customize = Button.new(); customize.text = "整备"; customize.custom_minimum_size.y = 30; customize.size_flags_horizontal = Control.SIZE_EXPAND_FILL; customize.add_theme_font_size_override("font_size", 13); actions.add_child(customize)
	customize.pressed.connect(func(): customize_requested.emit())
	replace = Button.new(); replace.text = "更换"; replace.custom_minimum_size.y = 30; replace.size_flags_horizontal = Control.SIZE_EXPAND_FILL; replace.add_theme_font_size_override("font_size", 13); actions.add_child(replace)
	replace.pressed.connect(func(): replace_requested.emit())
	_add_invalid_overlay()
func _frame(parent: Control, node_name: String) -> VBoxContainer:
	var panel := PanelContainer.new(); panel.name = node_name; panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL; parent.add_child(panel)
	var style = W.style("102c37", "3c6272"); style.content_margin_left = 5; style.content_margin_right = 5; style.content_margin_top = 3; style.content_margin_bottom = 3
	panel.add_theme_stylebox_override("panel", style)
	var contents := VBoxContainer.new(); contents.add_theme_constant_override("separation", 4); panel.add_child(contents); return contents
func _section_label(text: String) -> Label:
	var label := _label(text, 12); label.size_flags_horizontal = Control.SIZE_EXPAND_FILL; return label
func _label(value: String, font_size: int) -> Label:
	var node := Label.new(); node.text = value; node.add_theme_font_size_override("font_size", font_size)
	node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS; return node
func configure(config: Dictionary) -> void:
	var data: Dictionary = Session.model(config)
	var enabled := bool(config.get("enabled", true))
	unit_name.text = str(data.unit.name) if enabled else "未配属"
	unit_name.tooltip_text = unit_name.text
	W.affiliation_tags(metadata, data.unit.get("tags", [])); metadata.visible = enabled
	var number: int = Session.hangar_number(config)
	inventory_number.text = "#%03d" % number if enabled and number > 0 else ""
	role.role = data.unit.get("combatRole", "normal")
	preview.configure(config)
	if mode == "formation":
		$Column/Body.visible = enabled
		$Column/Empty.visible = not enabled
	var amount: int = Session.loadout_cost(config)
	cost.text = "COST %d · CD %d秒" % [amount, amount / 5] if enabled else ""
	if cooldown:
		cost.text = "COST %d" % amount if enabled else "COST —"
		cooldown.text = "CD %d秒" % (amount / 5) if enabled else "CD —"
	for i in range(terrain_labels.size()):
		var terrain: Dictionary = data.unit.stats.get("adaptability", {})
		var active := enabled and (float(terrain.get("ground" if i == 0 else "space", 0)) >= 90 or i == 0 and float(terrain.get("air", 0)) >= 90)
		terrain_labels[i].get_parent().modulate.a = 1.0 if active else 0.35
		terrain_labels[i].tooltip_text = ("地面" if i == 0 else "宇宙") + ("适应" if active else "不适应")
	if mode == "formation":
		var mastery: Dictionary = Session.mastery_progress(str(config.get("unit", "")))
		var level_label: Label = find_child("MasteryLevel", true, false)
		var bar: ProgressBar = find_child("MasteryProgress", true, false)
		var exp_label: Label = find_child("MasteryText", true, false)
		level_label.text = "Lv.%d" % mastery.level if enabled else ""
		bar.max_value = 100
		bar.value = float(mastery.fraction) * 100 if enabled else 0
		exp_label.text = ("MAX" if mastery.level >= 5 else "%d / %d EXP" % [mastery.current, mastery.required]) if enabled else "— / — EXP"
		for i in range(4):
			var part: PanelContainer = find_child("Part%d" % i, true, false)
			var unlocked: bool = enabled and Session.part_slot_unlocked(str(config.unit), i)
			part.modulate.a = 1.0 if unlocked else 0.5
			part.tooltip_text = "零件槽 %d · 预留" % (i + 1) if unlocked else "机体练度 Lv.%d 解锁" % (i + 1)
			(part.get_child(0) as Label).text = "+" if unlocked else "锁"
	kit.text = str(data.get("kit_name", data.kit)) if enabled else "选择格纳库单位"
	kit.tooltip_text = kit.text; kit.disabled = not enabled
	if customize: customize.disabled = not enabled
	if pilot_name:
		pilot_name.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED if enabled else Node.AUTO_TRANSLATE_MODE_INHERIT
		pilot_name.text = str(config.get("pilot_name", Session.pilot_name)) if enabled else "未配属驾驶员"
func _add_invalid_overlay() -> void:
	invalid_overlay = ColorRect.new()
	invalid_overlay.name = "InvalidOverlay"
	invalid_overlay.color = Color(0, 0, 0, 0.59)
	invalid_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	invalid_overlay.clip_contents = true
	preview.add_child(invalid_overlay)
	invalid_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	reasons = _label("", 13)
	reasons.name = "Reasons"
	reasons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reasons.add_theme_color_override("font_color", Color("ff9992"))
	reasons.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reasons.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reasons.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	reasons.clip_text = true
	invalid_overlay.add_child(reasons)
	reasons.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	invalid_overlay.hide()

func set_reasons(messages: Array[String]) -> void:
	reasons.text = "\n".join(messages)
	invalid_overlay.visible = not messages.is_empty()
	tooltip_text = reasons.text
