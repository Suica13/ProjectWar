extends SceneTree
var failures := 0
var checks := 0
func check(value, text):
	checks += 1
	if not value: failures += 1; push_error(text)
func _initialize(): call_deferred("run")
func settle():
	for i in range(8): await process_frame
func run():
	var tech = load("res://scripts/core/technology.gd")
	var document = load("res://scripts/developer/technology_document.gd")
	tech.definition = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/technology.json"))
	var data: Dictionary = tech.data().duplicate(true)
	check(document.validate(data).is_empty(), "existing data validates")
	check(not document.connect_projects(data,"efsf_gm","efsf_early").is_empty(), "cycle rejected")
	check(not document.connect_projects(data,"zeon_early","efsf_early").is_empty(), "cross faction rejected")
	check(document.connect_projects(data,"efsf_v","efsf_gm").is_empty(), "valid prerequisite linked")
	document.remove_project(data,"efsf_v")
	check(not "efsf_v" in document.project(data,"efsf_gm").requires, "delete cleans outgoing dependencies")
	check(document.save(data,"user://technology_editor_revision.json").is_empty(), "save draft file")
	var saved = JSON.parse_string(FileAccess.get_file_as_string("user://technology_editor_revision.json"))
	check(saved.projects.size() == data.projects.size(), "saved projects preserved")
	var editor = load("res://scenes/developer/technology_editor.tscn").instantiate(); editor.save_path = "user://technology_editor_ui_revision.json"; root.size = Vector2i(1280,720); root.add_child(editor); await settle()
	check(editor.project_buttons.size() == 8, "editor reuses faction tree")
	editor.faction_buttons.ZEON.pressed.emit(); await settle(); check(editor.project_buttons.has("zeon_early"), "both factions editable")
	editor.command("new"); await settle()
	var id := "zeon_project_1"
	check(not tech.project(id).is_empty() and editor.dirty and is_instance_valid(editor.editor_dialog), "new card opens editor")
	editor.editor_dialog.find_child("ChooseUnlockUnits",true,false).pressed.emit(); await settle()
	var selection_dialog = editor.editor_dialog.get_node("UnlockUnitPicker")
	var picker = selection_dialog.get_node("Picker")
	check(picker.multi_select and picker.catalog_mode and picker.grid.get_child_count() <= 12, "unlock selection reuses paginated multi picker")
	picker.select(0); picker.select(1); picker.search.text = "no_result_test"; picker.refresh(); await settle()
	check(picker.selected_indices.size() == 2 and picker.cards.is_empty(), "multi selection survives search")
	picker.search.text = ""; picker.refresh(); await settle()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw; root.get_texture().get_image().save_png("res://artifacts/technology-editor-unit-picker.png")
	picker.confirm_requested.emit(); await settle()
	editor.editor_dialog.confirmed.emit(); await settle()
	check(tech.project(id).units.size() == 2, "confirmed unlock units saved to project")
	editor.command("connect"); editor.open_project("zeon_early"); editor.open_project(id); await settle()
	check("zeon_early" in tech.project(id).requires, "UI connects prerequisites")
	editor.command("disconnect"); editor.open_project("zeon_early"); editor.open_project(id); await settle()
	check(tech.project(id).requires.is_empty(), "UI disconnects prerequisites")
	editor.command("move")
	var original_position: Array = tech.project(id).position.duplicate()
	var down := InputEventMouseButton.new(); down.button_index = MOUSE_BUTTON_LEFT; down.pressed = true; editor._drag_node(id,down)
	var move := InputEventMouseMotion.new(); move.relative = Vector2(50,25); move.button_mask = MOUSE_BUTTON_MASK_LEFT; editor._drag_node(id,move)
	var up := InputEventMouseButton.new(); up.button_index = MOUSE_BUTTON_LEFT; up.pressed = false; editor._drag_node(id,up); await settle()
	check(tech.project(id).position == [int(original_position[0]) + 50, int(original_position[1]) + 25], "drag changes saved node position")
	editor.command("save"); check(not editor.dirty and FileAccess.file_exists(editor.save_path), "UI saves working document")
	editor.command("edit"); editor.open_project(id); await settle()
	check(editor.editor_dialog.size.x <= 1280 and editor.editor_dialog.size.y <= 720, "inspector fits screen")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw; root.get_texture().get_image().save_png("res://artifacts/technology-editor-inspector.png")
	editor.editor_dialog.custom_action.emit("delete"); await settle()
	var deletion = editor.editor_dialog.get_children().filter(func(node): return node is ConfirmationDialog)[0]
	deletion.confirmed.emit(); await settle()
	check(tech.project(id).is_empty(), "delete confirmation removes project")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw; root.get_texture().get_image().save_png("res://artifacts/technology-editor.png")
	editor.queue_free(); await settle(); check(tech.project(id).is_empty(), "editor does not alter running catalog without loading saved file")
	print("TECH EDITOR checks=",checks," failures=",failures); quit(1 if failures else 0)
