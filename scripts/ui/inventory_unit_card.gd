extends Button
const W = preload("res://scripts/ui/menu_widgets.gd")
const CARD_WIDTH := 210
var inventory_index := 0
var configuration: Dictionary = {}
var show_pilot := true
var content: VBoxContainer

func _ready() -> void:
	custom_minimum_size = Vector2(CARD_WIDTH, 100)
	clip_contents = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var config: Dictionary = configuration if not configuration.is_empty() else Session.hangar_units[inventory_index]
	var model: Dictionary = Session.model(config)
	var column := VBoxContainer.new()
	content = column
	column.name = "Content"
	column.add_theme_constant_override("separation", 3)
	add_child(column)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 5
	column.offset_right = -5
	column.offset_top = 5
	column.offset_bottom = -5

	var header := HBoxContainer.new()
	header.name = "Header"
	header.add_theme_constant_override("separation", 4)
	column.add_child(header)
	var role = preload("res://scripts/ui/role_badge.gd").new()
	role.name = "Role"
	role.role = model.unit.get("combatRole", "normal")
	role.custom_minimum_size = Vector2(18, 18)
	header.add_child(role)
	var title := _label(header, str(model.unit.name), 12)
	title.name = "UnitName"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tags := HBoxContainer.new()
	tags.name = "Tags"
	tags.add_theme_constant_override("separation", 3)
	header.add_child(tags)
	W.affiliation_tags(tags, Array(model.unit.get("tags", [])))

	var body := HBoxContainer.new()
	body.name = "Body"
	body.add_theme_constant_override("separation", 3)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	var portrait_holder := Control.new()
	portrait_holder.name = "UnitPortrait"
	portrait_holder.custom_minimum_size = Vector2(64, 64)
	portrait_holder.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	body.add_child(portrait_holder)
	var entry: Dictionary = Catalog.index.get(str(config.unit), {})
	var portrait: TextureRect = W.unit_icon(str(entry.get("icon", "")), Vector2(64, 64))
	portrait.name = "Portrait"
	portrait_holder.add_child(portrait)
	portrait.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if show_pilot:
		var pilot := TextureRect.new()
		pilot.name = "PilotAvatar"
		pilot.texture = preload("res://scripts/ui/avatar_picker.gd").portrait()
		pilot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pilot.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pilot.custom_minimum_size = Vector2(20, 20)
		pilot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		portrait_holder.add_child(pilot)
		pilot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
		pilot.offset_left = 0
		pilot.offset_top = -20
		pilot.offset_right = 20
		pilot.offset_bottom = 0
		preload("res://scripts/ui/unit_portrait_frame.gd").apply(pilot)

	var equipment := VBoxContainer.new()
	equipment.name = "Equipment"
	equipment.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	equipment.add_theme_constant_override("separation", 3)
	body.add_child(equipment)
	var details := HBoxContainer.new()
	details.name = "Details"
	details.add_theme_constant_override("separation", 2)
	equipment.add_child(details)
	var amount: int = Session.loadout_cost(config)
	W.value_tag(details, str(amount), "COST", 10, "res://assets/ui/resources/unit_cost.svg")
	W.value_tag(details, "%d秒" % (amount / 5), "CD", 10, "res://assets/ui/resources/respawn_time.svg")
	var terrain_row := HBoxContainer.new()
	terrain_row.name = "Terrain"
	terrain_row.add_theme_constant_override("separation", 3)
	equipment.add_child(terrain_row)
	var terrain: Dictionary = model.unit.stats.get("adaptability", {})
	for key in ["ground", "space"]:
		var badge := PanelContainer.new()
		badge.name = key
		var badge_style = W.style("8e6340" if key == "ground" else "74516f", "426778")
		badge_style.content_margin_left = 3
		badge_style.content_margin_right = 3
		badge_style.content_margin_top = 1
		badge_style.content_margin_bottom = 1
		badge.add_theme_stylebox_override("panel", badge_style)
		badge.custom_minimum_size.y = 18
		terrain_row.add_child(badge)
		var active: bool = float(terrain.get(key, 0)) >= 90 or key == "ground" and float(terrain.get("air", 0)) >= 90
		badge.modulate.a = 1.0 if active else 0.35
		var caption := _label(badge, "地面" if key == "ground" else "宇宙", 9)
		caption.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		caption.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	if show_pilot:
		var slots: Array[String] = []
		for i in range(Session.formation.size()):
			var placed: Dictionary = Session.formation[i]
			if not placed.get("enabled", false):
				continue
			var linked_index := int(placed.get("hangar_index", -1))
			if linked_index == inventory_index or linked_index < 0 and Session.hangar_number(placed) == inventory_index + 1:
				slots.append(str(i + 1))
		var status := _label(details, "未编组" if slots.is_empty() else "槽位%s中" % "、".join(slots), 10)
		status.name = "FormationStatus"
		status.custom_minimum_size.x = 44
		status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		status.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var progress := Session.mastery_progress(str(config.unit))
		var bar := ProgressBar.new()
		bar.name = "MasteryProgress"
		bar.custom_minimum_size = Vector2(36,18)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.max_value = 100
		bar.value = float(progress.fraction) * 100
		bar.tooltip_text = "机体练度 Lv.%d  " % progress.level + ("MAX" if progress.level >= 5 else "%d / %d EXP" % [progress.current,progress.required])
		terrain_row.add_child(bar)
		var level := _label(bar, "Lv.%d" % progress.level, 10)
		level.name = "MasteryLevel"
		level.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		level.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		level.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		W.mastery_style(bar,level)
	var parts := HBoxContainer.new()
	parts.name = "Parts"
	parts.add_theme_constant_override("separation", 3)
	parts.alignment = BoxContainer.ALIGNMENT_BEGIN
	parts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	equipment.add_child(parts)
	for i in range(4):
		var part := PanelContainer.new()
		part.name = "Part%d" % i
		part.custom_minimum_size = Vector2(24, 24)
		part.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		var skin = W.style("102e39", "426778")
		skin.set_content_margin_all(1)
		part.add_theme_stylebox_override("panel", skin)
		parts.add_child(part)
		var mark := _label(part, "+", 14)
		mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		var unlocked: bool = Session.part_slot_unlocked(str(config.unit), i)
		part.tooltip_text = "零件槽 %d · 预留" % (i + 1) if unlocked else "机体练度 Lv.%d 解锁" % (i + 1)
		part.modulate.a = 1.0 if unlocked else 0.5
		mark.text = "+" if unlocked else "锁"
	_ignore_children(column)
	column.minimum_size_changed.connect(_fit_content)
	_fit_content()

func _fit_content() -> void:
	if content == null:
		return
	custom_minimum_size = Vector2(maxf(CARD_WIDTH, content.get_combined_minimum_size().x + 10), maxf(100, content.get_combined_minimum_size().y + 10))

func _label(parent: Node, value: String, font_size: int) -> Label:
	var node := Label.new()
	node.text = value
	node.tooltip_text = value
	node.add_theme_font_size_override("font_size", font_size)
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	parent.add_child(node)
	return node

func _ignore_children(node: Control) -> void:
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		if child is Control:
			_ignore_children(child)
