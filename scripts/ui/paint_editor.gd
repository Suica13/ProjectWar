extends PanelContainer

const W = preload("res://scripts/ui/menu_widgets.gd")
const PaintRules = preload("res://scripts/network/unit_paints.gd")
const STORE := "user://paint_presets/"
var config: Dictionary
var parts: Array = []
var part_indices: Array[int] = []
var selected_part := -1
var mappings: Dictionary = {}
var texture_cache: Dictionary = {}
var choices: ItemList
var part_search: LineEdit
var preview
var kit_picker: OptionButton
var kit_ids: Array = []
var color_title: Label
var color_count: Label
var color_rows: VBoxContainer
var zoom_label: Label
var terrain_buttons: Dictionary = {}
var dialog: FileDialog
var action := ""

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_theme_stylebox_override("panel", W.style("0c2530", "4d798b"))
	var root := VBoxContainer.new()
	add_child(root)
	var header := HBoxContainer.new()
	root.add_child(header)
	var heading := _label("涂装编辑 · " + str(Catalog.index.get(str(config.unit), {}).get("name", config.unit)))
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	for label in ["加载方案", "导入", "导出"]:
		_button(header, label, _command.bind(label))
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(columns)
	var left := _panel(columns, 180, 2.0)
	var left_box := VBoxContainer.new()
	left_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(left_box)
	left_box.add_child(_label("部件选择"))
	part_search = LineEdit.new()
	part_search.placeholder_text = "搜索部件"
	left_box.add_child(part_search)
	part_search.text_changed.connect(_filter_parts)
	choices = ItemList.new()
	choices.fixed_icon_size = Vector2i(36, 36)
	choices.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_box.add_child(choices)
	choices.item_selected.connect(func(index): _select(part_indices[index]))
	_button(left_box, "整机恢复原色", _restore_all)
	var center := _panel(columns, 300, 4.0)
	var center_box := VBoxContainer.new()
	center_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_child(center_box)
	var preview_header := HBoxContainer.new()
	center_box.add_child(preview_header)
	var preview_title := _label("单位预览")
	preview_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_header.add_child(preview_title)
	for terrain in ["ground", "space"]:
		var title := "地面" if terrain == "ground" else "宇宙"
		var button := _button(preview_header, title, _terrain.bind(terrain))
		terrain_buttons[terrain] = button
	preview = preload("res://scripts/ui/unit_preview.gd").new()
	preview.context = 1
	preview.custom_minimum_size.y = 280
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_box.add_child(preview)
	kit_picker = OptionButton.new()
	center_box.add_child(kit_picker)
	for variant in Catalog.definition(str(config.unit)).data.get("variants", []):
		var id := str(variant.get("id", ""))
		kit_ids.append(id)
		kit_picker.add_item(str(variant.get("name", id)))
		if id == str(config.get("kit", "")):
			kit_picker.select(kit_ids.size() - 1)
	kit_picker.item_selected.connect(_kit_selected)
	var controls := HBoxContainer.new()
	center_box.add_child(controls)
	_button(controls, "⟲", func(): _rotate(-PI / 2.0))
	_button(controls, "⟳", func(): _rotate(PI / 2.0))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.add_child(spacer)
	_button(controls, "－", func(): _zoom(-0.25))
	zoom_label = _label("100%")
	controls.add_child(zoom_label)
	_button(controls, "＋", func(): _zoom(0.25))
	var right := _panel(columns, 245, 3.0)
	var right_box := VBoxContainer.new()
	right_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(right_box)
	color_title = _label("颜色替换")
	right_box.add_child(color_title)
	color_count = _label("")
	right_box.add_child(color_count)
	var row_header := HBoxContainer.new()
	right_box.add_child(row_header)
	var source_heading := _label("原始颜色")
	source_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row_header.add_child(source_heading)
	var target_heading := _label("替换颜色")
	target_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row_header.add_child(target_heading)
	var colors_scroll := ScrollContainer.new()
	colors_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	colors_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	colors_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	right_box.add_child(colors_scroll)
	color_rows = VBoxContainer.new()
	color_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	colors_scroll.add_child(color_rows)
	_button(right_box, "恢复部件原色", _restore_part)
	var footer := HBoxContainer.new()
	root.add_child(footer)
	_button(footer, "取消修改", _close)
	var footer_space := Control.new()
	footer_space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(footer_space)
	_button(footer, "保存涂装方案", _save)
	_button(footer, "确认涂装", func(): _save(); _close())
	dialog = FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.add_filter("*.json", "涂装方案")
	add_child(dialog)
	dialog.file_selected.connect(_file_selected)
	_collect()
	var saved := STORE + str(config.unit).validate_filename() + ".json"
	if FileAccess.file_exists(saved):
		_load(saved)
	preview.configure(config)
	_terrain("ground")
	if not part_indices.is_empty():
		choices.select(0)
		_select(part_indices[0])

func _panel(parent: Container, minimum_width: int, ratio: float) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = minimum_width
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = ratio
	panel.add_theme_stylebox_override("panel", W.style("102c37", "426778"))
	parent.add_child(panel)
	return panel

func _label(value: String) -> Label:
	var result := Label.new()
	result.text = value
	result.add_theme_color_override("font_color", Color("bce9f6"))
	return result

func _button(parent: Node, value: String, callback: Callable) -> Button:
	var result := Button.new()
	result.text = value
	parent.add_child(result)
	result.pressed.connect(callback)
	return result

func _collect() -> void:
	var seen := {}
	for variant in Catalog.definition(str(config.unit)).data.get("variants", []):
		var option := config.duplicate(true)
		option.kit = str(variant.get("id", ""))
		var model: Dictionary = Catalog.model(option)
		for layer in model.unit.get("layers", []):
			var path := str(model.unit.materials.textures.get(layer.get("texture", ""), ""))
			if path.is_empty() or seen.has(path):
				continue
			seen[path] = true
			var name := str(layer.get("name", path.get_file().get_basename()))
			parts.append({"path": path, "name": name, "bone": str(layer.get("bone", ""))})
	parts.sort_custom(func(a, b): return str(a.name).naturalnocasecmp_to(str(b.name)) < 0)
	_filter_parts("")

func _filter_parts(query: String) -> void:
	if choices == null:
		return
	choices.clear()
	part_indices.clear()
	var needle := query.strip_edges().to_lower()
	for index in range(parts.size()):
		var part: Dictionary = parts[index]
		if not needle.is_empty() and not (str(part.name) + " " + str(part.bone) + " " + str(part.path)).to_lower().contains(needle):
			continue
		var source: Texture2D = load(str(part.path))
		choices.add_item(str(part.name), source)
		choices.set_item_tooltip(choices.item_count - 1, str(part.bone) + "\n" + str(part.path))
		part_indices.append(index)
	if selected_part >= 0:
		var list_index := part_indices.find(selected_part)
		if list_index >= 0:
			choices.select(list_index)

func _select(index: int) -> void:
	if index < 0 or index >= parts.size():
		return
	selected_part = index
	var path := str(parts[index].path)
	color_title.text = str(parts[index].name) + " · 颜色替换"
	var colors := PaintRules.colors_for(path)
	color_count.text = "原始颜色 " + str(colors.size()) + " 种"
	_build_color_rows(path, colors)

func _build_color_rows(path: String, colors: Array) -> void:
	for child in color_rows.get_children():
		color_rows.remove_child(child)
		child.queue_free()
	var mapping: Dictionary = mappings.get(path, {})
	for original_hex in colors:
		var old_hex := str(original_hex)
		var target_hex := str(mapping.get(old_hex, old_hex))
		var frame := PanelContainer.new()
		frame.add_theme_stylebox_override("panel", W.style("14313d", "426778"))
		color_rows.add_child(frame)
		var row := HBoxContainer.new()
		frame.add_child(row)
		var source_box := VBoxContainer.new()
		source_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(source_box)
		var source_swatch := ColorRect.new()
		source_swatch.color = Color(old_hex)
		source_swatch.custom_minimum_size.y = 28
		source_swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		source_box.add_child(source_swatch)
		var source_hex := _label("#" + old_hex.to_upper())
		source_hex.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		source_box.add_child(source_hex)
		row.add_child(_label("→"))
		var target_box := VBoxContainer.new()
		target_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(target_box)
		var picker := ColorPickerButton.new()
		picker.color = Color(target_hex)
		picker.custom_minimum_size.y = 28
		target_box.add_child(picker)
		var target_label := _label("#" + target_hex.to_upper())
		target_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		target_box.add_child(target_label)
		picker.color_changed.connect(_replace_color.bind(old_hex, target_label))

func _replace_color(value: Color, old_hex: String, target_label: Label) -> void:
	if selected_part < 0:
		return
	var path := str(parts[selected_part].path)
	var replacement := Color(value.r, value.g, value.b).to_html(false)
	if not mappings.has(path):
		mappings[path] = {}
	if replacement == old_hex:
		mappings[path].erase(old_hex)
	else:
		mappings[path][old_hex] = replacement
	if mappings[path].is_empty():
		mappings.erase(path)
	target_label.text = "#" + replacement.to_upper()
	_refresh_preview(path)

func _refresh_preview(changed_path: String = "") -> void:
	if preview == null or preview.visual == null:
		return
	if not changed_path.is_empty():
		texture_cache.erase(changed_path)
		preview.visual.paint_overrides.erase(changed_path)
	for path in mappings:
		if not texture_cache.has(path):
			var image: Image = PaintRules.render(str(path), mappings[path])
			if image != null:
				texture_cache[path] = ImageTexture.create_from_image(image)
		if texture_cache.has(path):
			preview.visual.paint_overrides[path] = texture_cache[path]
	for name in preview.visual.sprites:
		var path := str(preview.visual.last_texture_paths.get(name, ""))
		if not path.is_empty():
			preview.visual.sprites[name].texture = preview.visual._layer_texture(str(name), path)
	preview.viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _restore_part() -> void:
	if selected_part < 0:
		return
	var path := str(parts[selected_part].path)
	mappings.erase(path)
	_refresh_preview(path)
	_select(selected_part)

func _restore_all() -> void:
	mappings.clear()
	texture_cache.clear()
	if preview != null and preview.visual != null:
		preview.visual.paint_overrides.clear()
	_refresh_preview()
	if selected_part >= 0:
		_select(selected_part)

func _terrain(value: String) -> void:
	if preview == null:
		return
	preview.terrain_background = value
	preview.fit()
	for key in terrain_buttons:
		terrain_buttons[key].add_theme_stylebox_override("normal", W.style("205165" if key == value else "102c37", "70b4c9" if key == value else "426778"))

func _kit_selected(index: int) -> void:
	if index < 0 or index >= kit_ids.size():
		return
	config.kit = kit_ids[index]
	preview.configure(config)
	_refresh_preview()

func _rotate(amount: float) -> void:
	preview.preview_rotation = wrapf(preview.preview_rotation + amount, -PI, PI)
	preview.fit()

func _zoom(amount: float) -> void:
	preview.preview_zoom = clampf(preview.preview_zoom + amount, 0.5, 3.0)
	zoom_label.text = str(roundi(preview.preview_zoom * 100)) + "%"
	preview.fit()

func _document() -> Dictionary:
	var parts_data := {}
	for path in mappings:
		var mapping: Dictionary = PaintRules.validate_mapping(str(config.unit), str(path), mappings[path])
		if not mapping.is_empty():
			parts_data[path] = mapping
	return {"version": 2, "unit": str(config.unit), "parts": parts_data}

func _apply(doc: Dictionary) -> void:
	mappings = PaintRules.document_maps(str(config.unit), doc)
	texture_cache.clear()
	if preview != null and preview.visual != null:
		preview.visual.paint_overrides.clear()
	_refresh_preview()
	if selected_part >= 0:
		_select(selected_part)

func _save() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(STORE))
	_write(STORE + str(config.unit).validate_filename() + ".json")
	PaintRules.clear_local(str(config.unit))
	LobbyClient.sync_paint(str(config.unit))

func _command(value: String) -> void:
	if value == "加载方案":
		var path := STORE + str(config.unit).validate_filename() + ".json"
		if FileAccess.file_exists(path):
			_load(path)
		return
	action = value
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE if value == "导入" else FileDialog.FILE_MODE_SAVE_FILE
	dialog.popup_centered_ratio(0.75)

func _file_selected(filename: String) -> void:
	if action == "导入":
		_load(filename)
	else:
		_write(filename)

func _write(filename: String) -> void:
	var file := FileAccess.open(filename, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_document(), "\t"))

func _load(filename: String) -> void:
	var doc = JSON.parse_string(FileAccess.get_file_as_string(filename))
	if doc is Dictionary:
		_apply(doc)

func _close() -> void:
	get_parent().get_parent().queue_free()
