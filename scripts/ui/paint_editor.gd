extends PanelContainer
signal paint_saved

const W = preload("res://scripts/ui/menu_widgets.gd")
const PaintRules = preload("res://scripts/network/unit_paints.gd")
const STORE := "user://paint_presets/"
var palette_file := STORE + "palette.json"
var config: Dictionary
var hangar_index := -1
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
var color_mode := "part"
var color_tabs: Dictionary = {}
var restore_part_button: Button
var palette_colors: Array = ["e0e3d9","b6c2bc","849b9a","52676c","283d47","c3caa8","788c64","526950","384e42","263c35","dfb58c","b48d6f","956e5b","704b43","4e3832","c25b57","954448","5d7896","425878","785f83","e9bf67","bd8751","82a9b7","b883a8","e787af"]
var palette_grid: GridContainer
var current_scheme := "default"
var current_scheme_name := "默认方案"
var scheme_dialog: AcceptDialog
var scheme_list: ItemList
var scheme_entries: Array = []
var scheme_name_dialog: ConfirmationDialog
var scheme_name_input: LineEdit
var delete_dialog: ConfirmationDialog
var name_action := ""
var pending_close := false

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
	_button(header, "加载方案", _show_schemes)
	for label in ["导入", "导出"]:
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
	preview.raw_kit_preview = true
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
	var tabs := HBoxContainer.new()
	right_box.add_child(tabs)
	for mode in ["part", "all"]:
		var tab := _button(tabs, "当前部件" if mode == "part" else "全部替换", _set_mode.bind(mode))
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		color_tabs[mode] = tab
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
	restore_part_button = _button(right_box, "恢复部件原色", _restore_part)
	var palette_panel := PanelContainer.new()
	palette_panel.custom_minimum_size.y = 200
	palette_panel.add_theme_stylebox_override("panel", W.style("14313d", "426778"))
	right_box.add_child(palette_panel)
	var palette_box := VBoxContainer.new()
	palette_panel.add_child(palette_box)
	var palette_head := HBoxContainer.new()
	palette_box.add_child(palette_head)
	var palette_title := _label("我的调色板")
	palette_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	palette_head.add_child(palette_title)
	_button(palette_head, "+", _add_palette_color)
	_button(palette_head, "−", _remove_palette_color)
	var palette_scroll := ScrollContainer.new()
	palette_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	palette_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	palette_box.add_child(palette_scroll)
	palette_grid = GridContainer.new()
	palette_grid.columns = 5
	palette_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	palette_scroll.add_child(palette_grid)
	var palette_actions := HBoxContainer.new()
	palette_box.add_child(palette_actions)
	_button(palette_actions, "读取调色板", _load_palette)
	_button(palette_actions, "保存调色板", _save_palette)
	_load_palette()
	_build_palette()
	var footer := HBoxContainer.new()
	root.add_child(footer)
	_button(footer, "取消修改", _close)
	var footer_space := Control.new()
	footer_space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(footer_space)
	_button(footer, "保存涂装方案", _save)
	_button(footer, "确认涂装", _confirm_paint)
	dialog = FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.add_filter("*.json", "涂装方案")
	add_child(dialog)
	dialog.file_selected.connect(_file_selected)
	scheme_dialog = AcceptDialog.new()
	scheme_dialog.title = "涂装方案"
	scheme_dialog.get_ok_button().text = "关闭"
	add_child(scheme_dialog)
	var scheme_box := VBoxContainer.new()
	scheme_box.custom_minimum_size = Vector2(440, 320)
	scheme_dialog.add_child(scheme_box)
	scheme_box.add_child(_label("选择方案后立即用于当前格纳库单位"))
	scheme_list = ItemList.new()
	scheme_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scheme_box.add_child(scheme_list)
	scheme_list.item_selected.connect(_choose_scheme)
	var actions := HBoxContainer.new()
	scheme_box.add_child(actions)
	_button(actions, "新建", _new_scheme)
	_button(actions, "改名", _rename_scheme)
	_button(actions, "删除", _ask_delete_scheme)
	scheme_name_dialog = ConfirmationDialog.new()
	scheme_name_dialog.title = "涂装方案名称"
	scheme_name_input = LineEdit.new()
	scheme_name_input.placeholder_text = "输入方案名称"
	scheme_name_dialog.add_child(scheme_name_input)
	add_child(scheme_name_dialog)
	scheme_name_dialog.confirmed.connect(_confirm_scheme_name)
	delete_dialog = ConfirmationDialog.new()
	delete_dialog.title = "删除涂装方案"
	delete_dialog.dialog_text = "删除后，所有使用该方案的格纳库单位将恢复原色。"
	add_child(delete_dialog)
	delete_dialog.confirmed.connect(_delete_scheme)
	_collect()
	current_scheme = str(config.get("paint_scheme", "default"))
	current_scheme_name = "原色" if current_scheme == "none" else "默认方案"
	var saved := PaintRules.scheme_path(str(config.unit), current_scheme)
	if not saved.is_empty() and FileAccess.file_exists(saved):
		_load(saved)
	preview.configure(_preview_config())
	_terrain("ground")
	if not part_indices.is_empty():
		choices.select(0)
		_select(part_indices[0])
	_set_mode("part")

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
			parts.append({"path": path, "name": name, "bone": str(layer.get("bone", "")), "scope": _texture_scope(path, str(layer.get("bone", "")))})
	parts.sort_custom(func(a, b): return str(a.name).naturalnocasecmp_to(str(b.name)) < 0)
	_filter_parts("")

func _texture_scope(path: String, bone: String) -> String:
	if bone.ends_with("_WeaponRoot"):
		return "weapon"
	return "unit" if path.simplify_path().begins_with("res://assets/units/") else "weapon"

func _color_sort_key(hex: String) -> Vector4:
	var color := Color(hex)
	if color.s < 0.14:
		return Vector4(-1.0, color.v, color.s, 0.0)
	return Vector4(floorf(color.h * 12.0), color.h, color.v, color.s)

func _similar_color_first(a, b) -> bool:
	var left := _color_sort_key(str(a))
	var right := _color_sort_key(str(b))
	if left.x != right.x:
		return left.x < right.x
	if left.y != right.y:
		return left.y < right.y
	if left.z != right.z:
		return left.z < right.z
	if left.w != right.w:
		return left.w < right.w
	return str(a) < str(b)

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
	colors.sort_custom(_similar_color_first)
	color_count.text = "原始颜色 " + str(colors.size()) + " 种"
	_build_color_rows(path, colors)

func _build_color_rows(path: String, colors: Array, scope: String = "", clear_existing: bool = true) -> void:
	if clear_existing:
		for child in color_rows.get_children():
			color_rows.remove_child(child)
			child.queue_free()
	var mapping: Dictionary = mappings.get(path, {})
	for original_hex in colors:
		var old_hex := str(original_hex)
		var target_hex := str(mapping.get(old_hex, old_hex))
		if color_mode == "all":
			for part in parts:
				var candidate: Dictionary = mappings.get(str(part.path), {})
				if (scope.is_empty() or str(part.get("scope", "")) == scope) and candidate.has(old_hex):
					target_hex = str(candidate[old_hex])
					break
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
		if color_mode == "all":
			picker.color_changed.connect(_replace_global_color.bind(old_hex, target_label, scope))
		else:
			picker.color_changed.connect(_replace_color.bind(old_hex, target_label))

func _set_mode(mode: String) -> void:
	color_mode = mode
	for key in color_tabs:
		color_tabs[key].add_theme_stylebox_override("normal", W.style("205165" if key == mode else "102c37", "70b4c9" if key == mode else "426778"))
	restore_part_button.text = "整机恢复原色" if mode == "all" else "恢复部件原色"
	if mode == "part":
		_select(selected_part)
		return
	for child in color_rows.get_children():
		color_rows.remove_child(child)
		child.queue_free()
	var total := 0
	for scope in ["unit", "weapon"]:
		var unique := {}
		for part in parts:
			if str(part.get("scope", "")) != scope:
				continue
			for hex in PaintRules.colors_for(str(part.path)):
				unique[str(hex)] = true
		var colors: Array = unique.keys()
		colors.sort_custom(_similar_color_first)
		total += colors.size()
		var section := _label(("\u673a\u4f53" if scope == "unit" else "\u6b66\u5668") + "  |  " + str(colors.size()) + " \u79cd\u539f\u59cb\u989c\u8272")
		section.add_theme_color_override("font_color", Color("87cbe0"))
		color_rows.add_child(section)
		_build_color_rows("", colors, scope, false)
	color_title.text = "\u6574\u673a \u00b7 \u5168\u90e8\u989c\u8272\u66ff\u6362"
	color_count.text = "\u673a\u4f53\u548c\u6b66\u5668\u5206\u522b\u53bb\u91cd\uff0c\u5171 " + str(total) + " \u9879"

func _replace_global_color(value: Color, old_hex: String, target_label: Label, scope: String = "") -> void:
	var replacement := Color(value.r, value.g, value.b).to_html(false)
	var changed := {}
	for part in parts:
		if not scope.is_empty() and str(part.get("scope", "")) != scope:
			continue
		var path := str(part.path)
		if not PaintRules.colors_for(path).has(old_hex):
			continue
		if not mappings.has(path):
			mappings[path] = {}
		if replacement == old_hex:
			mappings[path].erase(old_hex)
		else:
			mappings[path][old_hex] = replacement
		if mappings[path].is_empty():
			mappings.erase(path)
		changed[path] = true
	target_label.text = "#" + replacement.to_upper()
	for path in changed:
		texture_cache.erase(path)
		if preview != null and preview.visual != null:
			preview.visual.paint_overrides.erase(path)
	_refresh_preview()

func _build_palette() -> void:
	if palette_grid == null:
		return
	for child in palette_grid.get_children():
		palette_grid.remove_child(child)
		child.queue_free()
	for index in range(palette_colors.size()):
		var picker := ColorPickerButton.new()
		picker.color = Color(str(palette_colors[index]))
		picker.custom_minimum_size = Vector2(30, 26)
		picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		picker.color_changed.connect(func(value: Color): palette_colors[index] = Color(value.r, value.g, value.b).to_html(false))
		palette_grid.add_child(picker)

func _add_palette_color() -> void:
	if palette_colors.size() >= 100:
		return
	palette_colors.append("ffffff")
	_build_palette()

func _remove_palette_color() -> void:
	if palette_colors.is_empty():
		return
	palette_colors.pop_back()
	_build_palette()

func _save_palette() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(STORE))
	var file := FileAccess.open(palette_file, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"version": 1, "colors": palette_colors}, "\t"))

func _load_palette() -> void:
	var path := palette_file
	if not FileAccess.file_exists(path):
		return
	var doc = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not doc is Dictionary or not doc.get("colors") is Array:
		return
	var colors: Array = []
	for value in doc.colors.slice(0, 100):
		var hex := str(value).trim_prefix("#").to_lower()
		if PaintRules.valid_hex(hex):
			colors.append(hex)
	palette_colors = colors
	_build_palette()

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

func _restore_current_scope() -> void:
	if color_mode == "all":
		_restore_all()
	else:
		_restore_part()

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
	if color_mode == "all":
		_set_mode("all")
	elif selected_part >= 0:
		_select(selected_part)

func _terrain(value: String) -> void:
	if preview == null:
		return
	preview.terrain_background = value
	preview.fit()
	for key in terrain_buttons:
		terrain_buttons[key].add_theme_stylebox_override("normal", W.style("205165" if key == value else "102c37", "70b4c9" if key == value else "426778"))

func _preview_config() -> Dictionary:
	var result := config.duplicate(true)
	result.paint_scheme = "none"
	for key in ["main_slots", "secondary_slots", "shield_id", "ai_preset"]:
		result.erase(key)
	return result

func _kit_selected(index: int) -> void:
	if index < 0 or index >= kit_ids.size():
		return
	config.kit = kit_ids[index]
	preview.configure(_preview_config())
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
	return {"version": 2, "unit": str(config.unit), "name": current_scheme_name, "parts": parts_data}

func _apply(doc: Dictionary) -> void:
	mappings = PaintRules.document_maps(str(config.unit), doc)
	texture_cache.clear()
	if preview != null and preview.visual != null:
		preview.visual.paint_overrides.clear()
	_refresh_preview()
	if color_mode == "all":
		_set_mode("all")
	elif selected_part >= 0:
		_select(selected_part)

func _save() -> bool:
	if current_scheme == "none":
		_open_name_dialog("save_new")
		return false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(STORE))
	var filename := PaintRules.scheme_path(str(config.unit), current_scheme)
	if filename.is_empty() or not _write(filename):
		return false
	PaintRules.clear_local(str(config.unit))
	if hangar_index >= 0 and not Session.set_hangar_paint_scheme(hangar_index, current_scheme):
		return false
	LobbyClient.sync_paint(str(config.unit))
	paint_saved.emit()
	_refresh_scheme_list()
	return true

func _confirm_paint() -> void:
	if current_scheme == "none" and mappings.is_empty():
		_close()
	elif _save():
		_close()
	elif current_scheme == "none":
		pending_close = true

func _show_schemes() -> void:
	_refresh_scheme_list()
	scheme_dialog.popup_centered(Vector2i(480, 400))

func _refresh_scheme_list() -> void:
	if scheme_list == null:
		return
	scheme_entries = PaintRules.saved_schemes(str(config.unit))
	scheme_list.clear()
	scheme_list.add_item("原色（不使用涂装）")
	for entry in scheme_entries:
		scheme_list.add_item(str(entry.name))
	var selected := 0
	for index in range(scheme_entries.size()):
		if str(scheme_entries[index].id) == current_scheme:
			selected = index + 1
			break
	scheme_list.select(selected)

func _choose_scheme(index: int) -> void:
	var scheme := "none" if index == 0 else str(scheme_entries[index - 1].id) if index <= scheme_entries.size() else ""
	if scheme.is_empty():
		return
	if hangar_index >= 0 and not Session.set_hangar_paint_scheme(hangar_index, scheme):
		return
	current_scheme = scheme
	current_scheme_name = "原色" if scheme == "none" else str(scheme_entries[index - 1].name)
	if scheme == "none":
		_apply({"unit": str(config.unit), "parts": {}})
	else:
		_load(PaintRules.scheme_path(str(config.unit), scheme))
	config.paint_scheme = scheme
	paint_saved.emit()

func _open_name_dialog(mode: String) -> void:
	name_action = mode
	scheme_name_input.text = current_scheme_name if mode == "rename" else ""
	scheme_name_dialog.popup_centered(Vector2i(320, 130))

func _new_scheme() -> void:
	_open_name_dialog("new")

func _rename_scheme() -> void:
	if current_scheme == "none":
		return
	_open_name_dialog("rename")

func _confirm_scheme_name() -> void:
	var title := scheme_name_input.text.strip_edges().left(40)
	if title.is_empty():
		return
	if name_action == "new" or name_action == "save_new":
		var preserve_current := name_action == "save_new"
		current_scheme = str(Time.get_ticks_usec()).sha256_text().left(16)
		current_scheme_name = title
		config.paint_scheme = current_scheme
		if not preserve_current:
			_apply({"unit": str(config.unit), "parts": {}})
		if _save() and pending_close:
			pending_close = false
			_close()
	elif name_action == "rename" and current_scheme != "none":
		var filename := PaintRules.scheme_path(str(config.unit), current_scheme)
		var doc = JSON.parse_string(FileAccess.get_file_as_string(filename))
		if not doc is Dictionary:
			return
		doc.name = title
		var file := FileAccess.open(filename, FileAccess.WRITE)
		if file == null:
			return
		file.store_string(JSON.stringify(doc, "	"))
		file.flush()
		file = null
		current_scheme_name = title
		_refresh_scheme_list()

func _ask_delete_scheme() -> void:
	if current_scheme == "none":
		return
	delete_dialog.popup_centered()

func _delete_scheme() -> void:
	if current_scheme == "none":
		return
	var deleted := current_scheme
	var filename := PaintRules.scheme_path(str(config.unit), deleted)
	if filename.is_empty() or not Session.clear_saved_paint_scheme(str(config.unit), deleted):
		return
	if DirAccess.remove_absolute(ProjectSettings.globalize_path(filename)) != OK:
		return
	PaintRules.clear_local(str(config.unit))
	current_scheme = "none"
	current_scheme_name = "原色"
	config.paint_scheme = "none"
	_apply({"unit": str(config.unit), "parts": {}})
	LobbyClient.sync_paint(str(config.unit))
	paint_saved.emit()
	_refresh_scheme_list()

func _command(value: String) -> void:
	action = value
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE if value == "导入" else FileDialog.FILE_MODE_SAVE_FILE
	dialog.popup_centered_ratio(0.75)

func _file_selected(filename: String) -> void:
	if action == "导入":
		_load(filename)
	else:
		_write(filename)

func _write(filename: String) -> bool:
	if filename.is_empty():
		return false
	var file := FileAccess.open(filename, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(_document(), "	"))
	return file.get_error() == OK

func _load(filename: String) -> void:
	var doc = JSON.parse_string(FileAccess.get_file_as_string(filename))
	if doc is Dictionary:
		if filename.begins_with(STORE):
			current_scheme_name = str(doc.get("name", current_scheme_name))
		_apply(doc)

func _close() -> void:
	get_parent().get_parent().queue_free()
