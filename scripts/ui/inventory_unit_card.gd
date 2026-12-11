extends Button
const W = preload("res://scripts/ui/menu_widgets.gd")
var inventory_index := 0
var configuration: Dictionary = {}
var show_pilot := true
var content: VBoxContainer
func _ready():
	custom_minimum_size = Vector2(360 if show_pilot else 260, 154)
	clip_contents = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var config: Dictionary = configuration if not configuration.is_empty() else Session.hangar_units[inventory_index]
	var model: Dictionary = Session.model(config)
	var column := VBoxContainer.new(); content = column; column.name = "Content"; add_child(column); column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 5; column.offset_right = -5; column.offset_top = 5; column.offset_bottom = -5
	var header := HBoxContainer.new(); column.add_child(header)
	if show_pilot:
		var number := label(header, "#%03d" % (inventory_index + 1), 10); number.size_flags_horizontal = Control.SIZE_FILL; number.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING

	var role = preload("res://scripts/ui/role_badge.gd").new(); role.name = "Role"; role.role = model.unit.get("combatRole", "normal"); role.custom_minimum_size = Vector2(18,18); header.add_child(role)
	label(header, str(model.unit.name), 13)
	var tags := HBoxContainer.new(); tags.name = "Tags"; header.add_child(tags)
	var factions = preload("res://scripts/core/faction_rules.gd")
	for value in model.unit.get("tags", []):
		var key := str(value)
		var is_faction := false
		var color := "355c72"
		for group in factions.data().groups:
			if group.members.any(func(member): return member.id == key):
				is_faction = true; color = "225d91" if group.id == "order" else "923f4c"
		if is_faction or key.begins_with("00") or key.begins_with("UC"):
			var tag := PanelContainer.new(); tag.name = key; tags.add_child(tag)
			var skin = W.style(color, color); skin.content_margin_left = 4; skin.content_margin_right = 4; skin.content_margin_top = 1; skin.content_margin_bottom = 1; tag.add_theme_stylebox_override("panel", skin)
			var caption := label(tag, key, 10); caption.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING

	var body := HBoxContainer.new(); body.name = "Body"; body.size_flags_vertical = Control.SIZE_EXPAND_FILL; column.add_child(body)
	var unit := frame(body, "Unit", 0.8)
	var entry: Dictionary = Catalog.index.get(str(config.unit), {})
	var portrait_frame := AspectRatioContainer.new(); portrait_frame.name = "UnitPortrait"; portrait_frame.ratio = 1.0; portrait_frame.stretch_mode = AspectRatioContainer.STRETCH_FIT; portrait_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL; portrait_frame.custom_minimum_size = Vector2(54,54); unit.add_child(portrait_frame)
	portrait_frame.add_child(W.unit_icon(str(entry.get("icon", "")), Vector2(54,54)))
	label(unit, "机体练度 · 预留", 10)
	var progress := ProgressBar.new(); progress.name = "MasteryProgress"; progress.show_percentage = false; progress.custom_minimum_size.y = 17; unit.add_child(progress)
	var exp := label(progress, "— / — EXP", 10); exp.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); exp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var equipment := frame(body, "Equipment", 1.4)
	var row := HBoxContainer.new(); equipment.add_child(row)
	var amount: int = Session.loadout_cost(config)
	var price_tags := VBoxContainer.new(); price_tags.add_theme_constant_override("separation", 2); row.add_child(price_tags)
	W.value_tag(price_tags, "COST %d" % amount, "COST")
	W.value_tag(price_tags, "CD %d秒" % (amount / 5), "CD")
	var terrain: Dictionary = model.unit.stats.get("adaptability", {})
	var terrain_row := HBoxContainer.new(); terrain_row.name = "Terrain"; terrain_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL; terrain_row.alignment = BoxContainer.ALIGNMENT_END; terrain_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER; row.add_child(terrain_row)
	for key in ["ground", "space"]:
		var badge := PanelContainer.new(); badge.custom_minimum_size = Vector2(21,23); terrain_row.add_child(badge)
		var skin = W.style("8e6340" if key == "ground" else "74516f", "426778"); skin.content_margin_left = 3; skin.content_margin_right = 3; skin.content_margin_top = 2; skin.content_margin_bottom = 2; badge.add_theme_stylebox_override("panel", skin)
		var active: bool = float(terrain.get(key,0)) >= 90 or key == "ground" and float(terrain.get("air",0)) >= 90
		badge.modulate.a = 1.0 if active else 0.35
		var text := label(badge, "地面" if key == "ground" else "宇宙", 11); text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; text.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	var parts := HBoxContainer.new(); parts.name = "Parts"; parts.alignment = BoxContainer.ALIGNMENT_CENTER; equipment.add_child(parts)
	for i in range(4):
		var part := PanelContainer.new(); part.name = "Part%d" % i; part.custom_minimum_size = Vector2(38,38); part.size_flags_vertical = Control.SIZE_SHRINK_CENTER; part.add_theme_stylebox_override("panel", W.style("102e39", "426778")); parts.add_child(part)
		var mark := label(part, "+", 17); mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; part.tooltip_text = "零件槽 · 预留"
	var kit_frame := PanelContainer.new(); kit_frame.name = "Kit"; kit_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL; kit_frame.add_theme_stylebox_override("panel", W.style("204451", "426778")); equipment.add_child(kit_frame)
	var kit := preload("res://scripts/ui/scrolling_label.gd").new(); kit.name = "Name"; kit.text = str(model.get("kit_name", config.kit)); kit.font_size = 11; kit.vertical_padding = 4; kit_frame.add_child(kit)
	if show_pilot:
		var pilot := frame(body, "Pilot", 1)
		var pilot_row := HBoxContainer.new(); pilot.add_child(pilot_row)
		var portrait := TextureRect.new(); portrait.texture = preload("res://scripts/ui/avatar_picker.gd").portrait(); portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED; portrait.custom_minimum_size = Vector2(25,25); pilot_row.add_child(portrait)
		label(pilot_row, "驾驶员\n" + str(config.get("pilot_name", Session.pilot_name)), 10)
		var space := Control.new(); space.size_flags_vertical = Control.SIZE_EXPAND_FILL; pilot.add_child(space)
		var slots: Array[String] = []
		for i in range(Session.formation.size()):
			var placed: Dictionary = Session.formation[i]
			if placed.get("enabled", false) and placed.unit == config.unit and placed.kit == config.kit: slots.append(str(i + 1))
		var status := label(pilot, "未编组" if slots.is_empty() else "编组槽 " + "/".join(slots), 10); status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ignore_children(column)
	column.minimum_size_changed.connect(_fit_content)
	_fit_content()
func _fit_content():
	# Button does not propagate the minimum size of its container child.
	custom_minimum_size = content.get_combined_minimum_size() + Vector2(10,10)
func label(parent: Node, text_value: String, font_size: int) -> Label:
	var node := Label.new(); node.text = text_value; node.tooltip_text = text_value; node.add_theme_font_size_override("font_size", font_size); node.size_flags_horizontal = Control.SIZE_EXPAND_FILL; node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS; parent.add_child(node); return node
func frame(parent: Node, title: String, ratio: float) -> VBoxContainer:
	var panel := PanelContainer.new(); panel.name = title; panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL; panel.size_flags_stretch_ratio = ratio; var skin = W.style("102e39", "426778"); skin.content_margin_left = 5; skin.content_margin_right = 5; skin.content_margin_top = 4; skin.content_margin_bottom = 4; panel.add_theme_stylebox_override("panel", skin); parent.add_child(panel)
	var column := VBoxContainer.new(); panel.add_child(column); return column
func ignore_children(node: Control):
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		if child is Control: ignore_children(child)
