extends SceneTree

const PaintRules = preload("res://scripts/network/unit_paints.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var editor = load("res://scripts/ui/paint_editor.gd").new()
	editor.config = root.get_node("Session").default_config("RGM_79")
	root.add_child(editor)
	await process_frame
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
	editor._restore_part()
	if not editor.mappings.is_empty():
		push_error("Part restore kept color replacements")
		quit(1)
		return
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
	editor._restore_all()
	if not editor.mappings.is_empty():
		push_error("Whole-unit restore kept mappings")
		quit(1)
		return
	var columns: HBoxContainer = editor.get_child(0).get_child(1)
	print("PAINT_SMOKE_OK parts=", paths.size(), " colors=", colors.size(), " widths=", [columns.get_child(0).size.x, columns.get_child(1).size.x, columns.get_child(2).size.x], " bytes=", JSON.stringify(document).length())
	editor.queue_free()
	await process_frame
	await process_frame
	quit()
