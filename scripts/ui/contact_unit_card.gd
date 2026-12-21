extends PanelContainer
signal view_requested(id: String)
signal selected(id: String)
const W = preload("res://scripts/ui/menu_widgets.gd")
var unit_id := ""
var supply_preview := false

func _ready() -> void:
	custom_minimum_size = Vector2(210, 112)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_stylebox_override("panel", W.style("102d39", "527786"))
	var entry: Dictionary = Catalog.index.get(unit_id, {})
	if entry.is_empty(): return
	var config: Dictionary = Session.default_config(unit_id)
	var model: Dictionary = Session.model(config)
	var cost: int = Session.loadout_cost(config)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	add_child(column)
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 4)
	column.add_child(heading)
	var role = preload("res://scripts/ui/role_badge.gd").new()
	role.role = str(model.unit.get("combatRole", "normal"))
	role.custom_minimum_size = Vector2(18, 18)
	heading.add_child(role)
	var title := Label.new()
	title.text = str(entry.name)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	var tags := HBoxContainer.new()
	tags.add_theme_constant_override("separation", 3)
	heading.add_child(tags)
	W.affiliation_tags(tags, Array(model.unit.get("tags", [])))
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	column.add_child(body)
	var portrait = W.unit_icon(str(entry.get("icon", "")), Vector2(64, 64))
	portrait.name = "Portrait"
	body.add_child(portrait)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 3)
	body.add_child(info)
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 4)
	info.add_child(stats)
	W.value_tag(stats, str(cost), "COST", 10, "res://assets/ui/resources/unit_cost.svg")
	W.value_tag(stats, "%d秒" % (cost / 5), "CD", 10, "res://assets/ui/resources/respawn_time.svg")
	var terrain_row := HBoxContainer.new()
	terrain_row.add_theme_constant_override("separation", 3)
	info.add_child(terrain_row)
	var terrain: Dictionary = model.unit.stats.get("adaptability", {})
	for key in ["ground", "space"]:
		var active: bool = float(terrain.get(key, 0)) >= 90 or key == "ground" and float(terrain.get("air", 0)) >= 90
		var badge := PanelContainer.new()
		badge.name = key
		var skin = W.style("8e6340" if key == "ground" else "74516f", "426778")
		skin.set_content_margin_all(2)
		badge.add_theme_stylebox_override("panel", skin)
		badge.modulate.a = 1.0 if active else 0.35
		terrain_row.add_child(badge)
		var caption := Label.new()
		caption.text = "地面" if key == "ground" else "宇宙"
		caption.add_theme_font_size_override("font_size", 10)
		badge.add_child(caption)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 4)
	info.add_child(actions)
	if not supply_preview:
		var price := Label.new()
		price.name = "Price"
		var credits := int(entry.get("purchasePrice",0))
		var materials := int(entry.get("purchaseMaterials",0))
		price.text = tr("资金") + " %d\n" % credits + tr("物资") + " %d" % materials if credits + materials > 0 else "价格未设定"
		price.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		price.add_theme_font_size_override("font_size", 11)
		actions.add_child(price)
	else:
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(spacer)
	var view := Button.new()
	view.name = "View"
	view.text = "图鉴"
	view.custom_minimum_size.x = 52
	actions.add_child(view)
	view.pressed.connect(func(): view_requested.emit(unit_id))
	if not supply_preview:
		if unit_id not in Session.technology.unlocked_units:
			var lock := Label.new()
			lock.text = "未解锁"
			lock.modulate = Color("ffca80")
			lock.add_theme_font_size_override("font_size", 11)
			terrain_row.add_child(lock)
			portrait.modulate = Color(0.62,0.62,0.62)
		_pass_clicks(column)
		focus_mode = Control.FOCUS_ALL
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		gui_input.connect(func(event):
			if (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed and Rect2(Vector2.ZERO,size).has_point(event.position)) or event.is_action_pressed("ui_accept"):
				selected.emit(unit_id)
				accept_event())

func _pass_clicks(node: Node) -> void:
	if node is Button: return
	if node is Control: node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children(): _pass_clicks(child)

func highlight(active: bool) -> void:
	add_theme_stylebox_override("panel", W.style("18495d" if active else "102d39", "83ddff" if active else "527786"))
