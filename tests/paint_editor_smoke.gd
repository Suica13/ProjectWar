extends SceneTree

const PaintRules = preload("res://scripts/network/unit_paints.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var editor = load("res://scripts/ui/paint_editor.gd").new()
	editor.config = root.get_node("Session").default_config("RGM_79")
	root.add_child(editor)
	await process_frame
	editor._restore_all()
	var paths := {}
	for part in editor.parts:
		if paths.has(part.path):
			push_error("Duplicate independent texture in paint list")
			quit(1)
			return
		paths[part.path] = true
	if paths.is_empty() or editor.choices.item_count != paths.size():
		push_error("Paint texture list did not load")
		quit(1)
		return
	var chosen := -1
	for index in range(editor.parts.size()):
		if PaintRules.colors_for(str(editor.parts[index].path)).size() >= 3:
			chosen = index
			break
	if chosen < 0:
		push_error("Expected a multi-color source texture")
		quit(1)
		return
	editor._select(chosen)
	var path: String = str(editor.parts[chosen].path)
	var colors: Array = PaintRules.colors_for(path)
	var first: String = str(colors[0])
	var second: String = str(colors[1])
	var label := Label.new()
	editor._replace_color(Color("914bda"), first, label)
	editor._replace_color(Color("914bda"), second, label)
	editor._replace_color(Color("527da8"), first, label)
	var image: Image = PaintRules.render(path, editor.mappings[path])
	var original: Image = PaintRules.original(path)
	var first_pixels := 0
	var second_pixels := 0
	for y in range(original.get_height()):
		for x in range(original.get_width()):
			var before := original.get_pixel(x, y)
			var after := image.get_pixel(x, y)
			if before.a != after.a:
				push_error("Paint mapping changed original alpha")
				quit(1)
				return
			if before.a <= 0:
				continue
			if before.to_html(false) == first:
				first_pixels += 1
				if after.to_html(false) != "527da8":
					push_error("First source color was not remapped independently")
					quit(1)
					return
			elif before.to_html(false) == second:
				second_pixels += 1
				if after.to_html(false) != "914bda":
					push_error("Second source color merged with the first")
					quit(1)
					return
	if first_pixels == 0 or second_pixels == 0:
		push_error("Missing sampled source colors")
		quit(1)
		return
	var document: Dictionary = editor._document()
	if document.version != 2 or document.parts.size() != 1 or JSON.stringify(document).length() > 3000:
		push_error("Paint document did not store compact mappings")
		quit(1)
		return
	var scheme_id := str(Time.get_ticks_usec()).sha256_text().left(16)
	var scheme_path: String = PaintRules.scheme_path(str(editor.config.unit), scheme_id)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://paint_presets/"))
	editor.current_scheme_name = "Paint test"
	editor._write(scheme_path)
	if not PaintRules.saved_schemes(str(editor.config.unit)).any(func(entry): return entry.id == scheme_id):
		push_error("Named paint scheme did not appear in saved list")
		quit(1)
		return
	editor._restore_part()
	if not editor.mappings.is_empty():
		push_error("Part restore kept color replacements")
		quit(1)
		return
	editor._load(scheme_path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(scheme_path))
	editor._apply(document)
	if not editor.mappings.has(path) or editor.mappings[path][first] != "527da8":
		push_error("Paint scheme reload lost mappings")
		quit(1)
		return
	editor._terrain("space")
	editor._rotate(PI / 2.0)
	editor._zoom(0.25)
	if editor.preview.terrain_background != "space" or editor.preview.preview_zoom != 1.25 or is_zero_approx(editor.preview.preview_rotation):
		push_error("Preview terrain, rotation or zoom did not update")
		quit(1)
		return
	editor._set_mode("all")
	if editor.color_rows.get_child_count() < colors.size():
		push_error("Whole-unit color tab did not enumerate source colors")
		quit(1)
		return
	var shared := ""
	var shared_paths: Array = []
	for color in PaintRules.colors_for(str(editor.parts[0].path)):
		var matches: Array = editor.parts.filter(func(part): return PaintRules.colors_for(str(part.path)).has(color))
		if matches.size() > 1:
			shared = str(color)
			shared_paths = matches
			break
	if not shared.is_empty():
		editor._replace_global_color(Color("123abc"), shared, Label.new())
		for part in shared_paths:
			if str(editor.mappings[str(part.path)].get(shared, "")) != "123abc":
				push_error("Whole-unit replacement missed a texture with the same original color")
				quit(1)
				return
		editor._set_mode("all")
	editor._restore_all()
	var unit_parts: Array = editor.parts.filter(func(part): return str(part.get("scope", "")) == "unit")
	var weapon_parts: Array = editor.parts.filter(func(part): return str(part.get("scope", "")) == "weapon")
	if unit_parts.is_empty() or weapon_parts.is_empty():
		push_error("Whole-unit palette did not classify unit and weapon textures")
		quit(1)
		return
	editor._set_mode("all")
	var sections := 0
	for child in editor.color_rows.get_children():
		if child is Label:
			sections += 1
	if sections != 2:
		push_error("Whole-unit palette did not show separate unit and weapon sections")
		quit(1)
		return
	var unit_color: String = str(PaintRules.colors_for(str(unit_parts[0].path))[0])
	var unit_target := "abcdef" if unit_color != "abcdef" else "fedcba"
	editor._replace_global_color(Color(unit_target), unit_color, Label.new(), "unit")
	for part in weapon_parts:
		if editor.mappings.get(str(part.path), {}).get(unit_color, unit_color) != unit_color:
			push_error("Unit-only color replacement modified a weapon texture")
			quit(1)
			return
	var unit_applied := false
	for part in unit_parts:
		if PaintRules.colors_for(str(part.path)).has(unit_color) and editor.mappings.get(str(part.path), {}).get(unit_color, "") == unit_target:
			unit_applied = true
	if not unit_applied:
		push_error("Unit-only color replacement missed unit textures")
		quit(1)
		return
	var palette_before: int = editor.palette_colors.size()
	editor._add_palette_color()
	if editor.palette_colors.size() != palette_before + 1:
		push_error("Palette add did not update swatches")
		quit(1)
		return
	editor._remove_palette_color()
	if editor.palette_colors.size() != palette_before:
		push_error("Palette remove did not restore swatches")
		quit(1)
		return
	editor.palette_file = "user://paint_palette_smoke_" + str(Time.get_ticks_usec()) + ".json"
	editor._save_palette()
	editor.palette_colors = ["123abc"]
	editor._load_palette()
	if editor.palette_colors.size() != palette_before:
		push_error("Saved palette did not reload")
		quit(1)
		return
	DirAccess.remove_absolute(ProjectSettings.globalize_path(editor.palette_file))
	if editor.kit_ids.size() > 1:
		var alternate := 1 if editor.kit_ids[0] == str(editor.config.kit) else 0
		editor._kit_selected(alternate)
		if str(editor.preview.visual.model.kit) != str(editor.kit_ids[alternate]):
			push_error("Paint preview ignored selected weapon kit")
			quit(1)
			return
	editor._restore_all()
	if not editor.mappings.is_empty():
		push_error("Whole-unit restore kept mappings")
		quit(1)
		return
	var session = root.get_node("Session")
	var previous_save_path: String = session.save_path
	session.save_path = "user://paint_scheme_management_smoke.json"
	session.reset_formation()
	session.hangar_units = [session.default_config("RGM_79")]
	session.formation[0] = session.hangar_units[0].duplicate(true)
	session.formation[0].hangar_index = 0
	session.formation_presets.clear()
	session.active_formation = "default"
	editor.hangar_index = 0
	editor._new_scheme()
	editor.scheme_name_input.text = "Managed paint"
	editor._confirm_scheme_name()
	var managed_id: String = editor.current_scheme
	var managed_path: String = PaintRules.scheme_path("RGM_79", managed_id)
	if not FileAccess.file_exists(managed_path) or str(session.hangar_units[0].get("paint_scheme", "")) != managed_id or str(session.formation[0].get("paint_scheme", "")) != managed_id:
		push_error("New scheme was not assigned to hangar and formation")
		quit(1)
		return
	editor._rename_scheme()
	editor.scheme_name_input.text = "Renamed paint"
	editor._confirm_scheme_name()
	if not PaintRules.saved_schemes("RGM_79").any(func(entry): return entry.id == managed_id and entry.name == "Renamed paint"):
		push_error("Renamed scheme did not update saved list")
		quit(1)
		return
	editor._choose_scheme(0)
	if str(session.hangar_units[0].get("paint_scheme", "")) != "none":
		push_error("Choosing original paint did not update hangar")
		quit(1)
		return
	editor._refresh_scheme_list()
	var managed_index := -1
	for index in range(editor.scheme_entries.size()):
		if str(editor.scheme_entries[index].id) == managed_id:
			managed_index = index + 1
			break
	if managed_index < 1:
		push_error("Managed scheme missing from list")
		quit(1)
		return
	editor._choose_scheme(managed_index)
	if str(session.hangar_units[0].get("paint_scheme", "")) != managed_id:
		push_error("Choosing saved scheme did not update hangar")
		quit(1)
		return
	editor._delete_scheme()
	if FileAccess.file_exists(managed_path) or str(session.hangar_units[0].get("paint_scheme", "")) != "none":
		push_error("Deleting scheme did not restore original paint")
		quit(1)
		return
	session.save_path = previous_save_path
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://paint_scheme_management_smoke.json"))
	var columns: HBoxContainer = editor.get_child(0).get_child(1)
	print("PAINT_SMOKE_OK parts=", paths.size(), " colors=", colors.size(), " widths=", [columns.get_child(0).size.x, columns.get_child(1).size.x, columns.get_child(2).size.x], " bytes=", JSON.stringify(document).length())
	editor.queue_free()
	await process_frame
	await process_frame
	quit()
