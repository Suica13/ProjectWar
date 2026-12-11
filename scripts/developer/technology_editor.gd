extends "res://scripts/ui/development_page.gd"
const Document = preload("res://scripts/developer/technology_document.gd")
var save_path := "res://data/technology.json"
var dirty := false
var operation := "edit"
var source_id := ""
var dragging := ""
var drag_start := Vector2.ZERO
var editor_notice: Label
var editor_dialog: ConfirmationDialog
var original_definition: Dictionary
func _ready():
	original_definition = Tech.data().duplicate(true)
	Tech.definition = original_definition.duplicate(true)
	var backdrop := CanvasLayer.new(); backdrop.layer = -100; add_child(backdrop)
	var background := ColorRect.new(); background.color = Color("081e27"); background.mouse_filter = Control.MOUSE_FILTER_IGNORE; backdrop.add_child(background); background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	super._ready()
	var debug = find_child("AddTestPoints",true,false)
	if debug: debug.queue_free()
	var bar := HBoxContainer.new(); add_child(bar); move_child(bar,0)
	for spec in [["新增科技", "new"], ["编辑内容", "edit"], ["拖动排布", "move"], ["添加前置连线", "connect"], ["移除前置连线", "disconnect"], ["保存科技树", "save"], ["重新加载", "reload"]]:
		var button := Button.new(); button.text = spec[0]; bar.add_child(button); button.pressed.connect(func(): command(spec[1]))
	editor_notice = _label("科技树编辑器 · 点击卡片编辑，保存后写入 data/technology.json",12); add_child(editor_notice); move_child(editor_notice,1)
	get_tree().auto_accept_quit = false
func _exit_tree():
	Tech.definition = original_definition
	get_tree().auto_accept_quit = true
func _notification(what):
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if dirty: _confirm("存在未保存修改，退出并放弃修改？", func(): get_tree().quit())
		else: get_tree().quit()
func command(action: String):
	if action == "new":
		var n := 1; var id := faction.to_lower() + "_project_" + str(n)
		while not Tech.project(id).is_empty(): n += 1; id = faction.to_lower() + "_project_" + str(n)
		var position_y := 15
		for item in Tech.definition.projects:
			if item.faction == faction and int(item.position[0]) == 15: position_y = maxi(position_y, int(item.position[1]) + 145)
		Tech.definition.projects.append({"id":id,"name":"新科技项目","faction":faction,"era":"UC0079","cost":0,"costs":{"credits":0,"materials":0},"requires":[],"conditions":[],"units":[],"description":"","emblem":"research","position":[15,position_y]})
		_mark("已新增项目"); refresh(); operation = "edit"; open_project(id)
	elif action == "save":
		var error := Document.save(Tech.definition,save_path)
		if error.is_empty():
			dirty = false; editor_notice.text = "已保存科技树；原文件备份为 technology.json.bak"
			if save_path == "res://data/technology.json": original_definition = Tech.definition.duplicate(true)
		else: editor_notice.text = error
	elif action == "reload":
		_confirm("重新加载文件会放弃未保存修改，继续？", func():
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(save_path))
			if not parsed is Dictionary or not Document.validate(parsed).is_empty(): editor_notice.text = "文件格式或前置关系无效"; return
			Tech.definition = parsed; dirty = false; refresh(); editor_notice.text = "已重新加载")
	else:
		operation = action; source_id = ""
		editor_notice.text = {"edit":"点击科技卡片编辑内容", "move":"拖动卡片调整布局", "connect":"先点击前置科技，再点击后续科技", "disconnect":"先点击前置科技，再点击后续科技以移除连线"}.get(action, "")
func refresh():
	super.refresh()
	balance.text = "科技树编辑器 · " + str(Tech.data().factions.get(faction,faction))
	for id in project_buttons:
		var button: Button = project_buttons[id]
		var overlay = button.get_node_or_null("LockedOverlay")
		if overlay: button.remove_child(overlay); overlay.queue_free()
		button.gui_input.connect(func(event): _drag_node(id,event))
	var extent := Vector2(990,435)
	for item in canvas.projects: extent = extent.max(Vector2(item.position[0],item.position[1]) + Vector2(245,150))
	canvas.custom_minimum_size = extent
func _drag_node(id: String, event: InputEvent):
	if operation != "move": return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed: dragging = id; drag_start = project_buttons[id].position
		elif dragging == id:
			dragging = ""
			if project_buttons[id].position != drag_start: _mark("布局已修改"); refresh()
	elif event is InputEventMouseMotion and dragging == id and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		var point: Vector2 = (project_buttons[id].position + event.relative).max(Vector2.ZERO)
		project_buttons[id].position = point
		Tech.project(id).position = [int(point.x),int(point.y)]; canvas.queue_redraw()
func _mark(message: String):
	dirty = true
	if editor_notice: editor_notice.text = "未保存 · " + message
func _confirm(message: String, callback: Callable):
	var dialog := ConfirmationDialog.new(); dialog.dialog_text = message; dialog.title = "科技树编辑器"; add_child(dialog); _style_dialog(dialog)
	dialog.confirmed.connect(func(): callback.call(); dialog.queue_free()); dialog.canceled.connect(dialog.queue_free); dialog.popup_centered()
func open_project(id: String):
	if operation == "move": return
	if operation in ["connect","disconnect"]:
		if source_id.is_empty(): source_id = id; editor_notice.text = "前置：" + str(Tech.project(id).name) + "；请选择后续科技"; return
		var error := ""
		if operation == "connect": error = Document.connect_projects(Tech.definition,source_id,id)
		elif source_id in Tech.project(id).requires: Tech.project(id).requires.erase(source_id)
		else: error = "这两个项目之间没有该方向的连线"
		source_id = ""
		if error.is_empty(): _mark("前置关系已更新"); refresh()
		else: editor_notice.text = error
		return
	var item := Tech.project(id)
	if item.is_empty(): return
	if is_instance_valid(editor_dialog): editor_dialog.queue_free()
	editor_dialog = ConfirmationDialog.new(); editor_dialog.title = "编辑科技项目 · " + id; editor_dialog.ok_button_text = "应用修改"; editor_dialog.cancel_button_text = "取消"; editor_dialog.dialog_hide_on_ok = false; add_child(editor_dialog); _style_dialog(editor_dialog)
	var dialog := editor_dialog
	var overlay := CanvasLayer.new(); overlay.layer = 90; add_child(overlay)
	var shade := ColorRect.new(); shade.color = Color(0,0,0,0.62); overlay.add_child(shade); shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dialog.tree_exiting.connect(overlay.queue_free)
	var scroll := ScrollContainer.new(); scroll.custom_minimum_size = Vector2(730,460); dialog.add_child(scroll)
	var column := VBoxContainer.new(); column.size_flags_horizontal = Control.SIZE_EXPAND_FILL; scroll.add_child(column)
	var split := HBoxContainer.new(); column.add_child(split)
	var left := VBoxContainer.new(); left.custom_minimum_size.x = 330; left.size_flags_horizontal = Control.SIZE_EXPAND_FILL; split.add_child(left)
	var right := VBoxContainer.new(); right.custom_minimum_size.x = 350; right.size_flags_horizontal = Control.SIZE_EXPAND_FILL; split.add_child(right)
	var fields := GridContainer.new(); fields.columns = 2; left.add_child(fields)
	var name_input := _text_field(fields,"项目名称",str(item.name))
	var era := _text_field(fields,"年代",str(item.era))
	fields.add_child(_label("项目图标")); var emblem := OptionButton.new(); fields.add_child(emblem)
	var emblems := ["production","research","defense","special","prototype"]
	for title in ["量产","研发","装甲强化","特种","次世代"]: emblem.add_item(title)
	emblem.select(maxi(0,emblems.find(item.get("emblem","production"))))
	var icon_choice := {"path":str(item.get("icon",""))}
	var icon_preview = preload("res://scripts/ui/technology_emblem.gd").new(); icon_preview.kind = str(item.get("emblem","production")); icon_preview.icon_path = icon_choice.path; icon_preview.custom_minimum_size = Vector2(56,56); icon_preview.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN; left.add_child(icon_preview)
	emblem.item_selected.connect(func(index): icon_choice.path = ""; icon_preview.icon_path = ""; icon_preview.kind = emblems[index]; icon_preview.queue_redraw())
	var icon_buttons := HBoxContainer.new(); left.add_child(icon_buttons)
	var unit_icon := Button.new(); unit_icon.text = "选择单位图标"; icon_buttons.add_child(unit_icon)
	unit_icon.pressed.connect(func():
		var popup := ConfirmationDialog.new(); popup.borderless = true; dialog.add_child(popup); _style_dialog(popup)
		var picker = preload("res://scripts/ui/inventory_picker.gd").new(); picker.catalog_mode = true; popup.add_child(picker); popup.get_ok_button().hide(); popup.get_cancel_button().hide()
		picker.confirm_requested.connect(func():
			if picker.selected < 0: return
			icon_choice.path = str(Catalog.index[str(picker.configs[picker.selected].unit)].icon); icon_preview.icon_path = icon_choice.path; icon_preview.queue_redraw(); popup.queue_free())
		picker.cancel_requested.connect(popup.queue_free); popup.canceled.connect(popup.queue_free); popup.popup_centered(Vector2i(get_viewport_rect().size * Vector2(0.94,0.85))))
	var external := Button.new(); external.text = "导入外部图标"; icon_buttons.add_child(external)
	var icon_status := _label("",11); icon_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; left.add_child(icon_status)
	external.pressed.connect(func():
		var file := FileDialog.new(); file.access = FileDialog.ACCESS_FILESYSTEM; file.file_mode = FileDialog.FILE_MODE_OPEN_FILE; file.use_native_dialog = true; file.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; 图片"]); dialog.add_child(file)
		file.file_selected.connect(func(path):
			var imported := _import_project_icon(path)
			if imported.is_empty(): icon_status.text = "导入失败，请选择有效图片"
			else: icon_choice.path = imported; icon_preview.icon_path = imported; icon_preview.queue_redraw(); icon_status.text = "已保存到项目资源目录"
			file.queue_free())
		file.canceled.connect(file.queue_free); file.popup_centered_ratio(0.8))
	var costs: Dictionary = {}
	for spec in [["points","科技点",item.cost],["credits","金币",item.costs.get("credits",0)],["materials","物资",item.costs.get("materials",0)]]:
		fields.add_child(_label(spec[1])); var input := SpinBox.new(); input.min_value = 0; input.max_value = 100000000; input.step = 1; input.value = spec[2]; fields.add_child(input); costs[spec[0]] = input
	left.add_child(_label("项目说明")); var description := TextEdit.new(); description.text = item.get("description", ""); description.custom_minimum_size.y = 65; left.add_child(description)
	right.add_child(_label("解锁机体"))
	var selected: Dictionary = {}
	for unit in item.units: selected[str(unit)] = true
	var choose_units := Button.new(); choose_units.name = "ChooseUnlockUnits"; choose_units.text = "+ 选择解锁单位"; choose_units.custom_minimum_size.y = 36; right.add_child(choose_units)
	var units_scroll := ScrollContainer.new(); units_scroll.custom_minimum_size.y = 350; units_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL; units_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; right.add_child(units_scroll)
	var unit_cards := VBoxContainer.new(); unit_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL; units_scroll.add_child(unit_cards)
	_refresh_unlock_cards(unit_cards,selected)
	choose_units.pressed.connect(func(): _choose_unlock_units(dialog,unit_cards,selected))
	var prerequisites := _frame(left,"前置科技（也可通过主面板连线编辑）")
	var parent_checks: Dictionary = {}
	for candidate in Tech.data().projects:
		if candidate.faction != item.faction or candidate.id == id: continue
		var check := CheckBox.new(); check.text = candidate.name; check.button_pressed = candidate.id in item.requires; prerequisites.add_child(check); parent_checks[candidate.id] = check
	var conditions := _frame(left,"额外条件")
	for condition in item.get("conditions",[]): _condition_row(conditions,condition)
	var add := Button.new(); add.text = "+ 添加条件"; left.add_child(add); add.pressed.connect(func(): _condition_row(conditions,{}))
	var error := _label("",12); error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; column.add_child(error)
	dialog.add_button("删除科技",true,"delete")
	dialog.custom_action.connect(func(action):
		if action != "delete": return
		var confirm := ConfirmationDialog.new(); confirm.dialog_text = "删除此科技及所有指向它的前置连线？"; dialog.add_child(confirm); _style_dialog(confirm)
		confirm.confirmed.connect(func(): Document.remove_project(Tech.definition,id); _mark("项目已删除"); refresh(); dialog.queue_free())
		confirm.canceled.connect(confirm.queue_free); confirm.popup_centered())
	dialog.confirmed.connect(func():
		var previous := item.duplicate(true)
		item.name = name_input.text.strip_edges(); item.era = era.text.strip_edges(); item.emblem = emblems[emblem.selected]; item.description = description.text; item.icon = icon_choice.path
		item.cost = int(costs.points.value); item.costs = {"credits":int(costs.credits.value),"materials":int(costs.materials.value)}
		item.units = selected.keys(); item.requires = parent_checks.keys().filter(func(key): return parent_checks[key].button_pressed)
		item.conditions = []
		for row in conditions.get_children():
			if not row.has_meta("condition"): continue
			item.conditions.append({"type":"unit" if row.get_node("Type").selected == 0 else "mission", "id":row.get_node("Id").text.strip_edges(), "count":int(row.get_node("Count").value), "name":row.get_node("Name").text.strip_edges()})
		var validation := Document.validate(Tech.definition)
		if not validation.is_empty(): item.clear(); item.merge(previous); error.text = validation; return
		_mark("项目内容已修改"); refresh(); dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free); dialog.popup_centered(Vector2i(780,580))
func _text_field(parent: Node, title: String, value: String) -> LineEdit:
	parent.add_child(_label(title)); var input := LineEdit.new(); input.text = value; input.size_flags_horizontal = Control.SIZE_EXPAND_FILL; parent.add_child(input); return input
func _condition_row(parent: Node, value: Dictionary):
	var row := HBoxContainer.new(); row.set_meta("condition",true); parent.add_child(row)
	var type := OptionButton.new(); type.name = "Type"; type.add_item("持有机体"); type.add_item("完成任务"); type.select(1 if value.get("type", "unit") == "mission" else 0); row.add_child(type)
	for key in ["Id","Name"]:
		var text := LineEdit.new(); text.name = key; text.placeholder_text = "机体 / 任务 ID" if key == "Id" else "显示名称"; text.text = str(value.get(key.to_lower(),"")); text.size_flags_horizontal = Control.SIZE_EXPAND_FILL; text.custom_minimum_size.x = 45; row.add_child(text)
	var count := SpinBox.new(); count.name = "Count"; count.min_value = 1; count.max_value = 999; count.value = value.get("count",1); row.add_child(count)
	var remove := Button.new(); remove.text = "×"; row.add_child(remove); remove.pressed.connect(func(): parent.remove_child(row); row.queue_free())

func _refresh_unlock_cards(parent: Node, selected: Dictionary):
	W.clear(parent)
	if selected.is_empty(): parent.add_child(_label("尚未选择解锁单位",12))
	for id in selected:
		var card = preload("res://scripts/ui/inventory_unit_card.gd").new(); card.configuration = Session.default_config(id); card.show_pilot = false; parent.add_child(card)
		var remove := Button.new(); remove.text = "移除 " + str(Catalog.index.get(id, {}).get("name",id)); parent.add_child(remove)
		remove.pressed.connect(func(): selected.erase(id); _refresh_unlock_cards(parent,selected))
func _choose_unlock_units(owner: Window, cards: Node, selected: Dictionary):
	var dialog := ConfirmationDialog.new(); dialog.name = "UnlockUnitPicker"; dialog.borderless = true; owner.add_child(dialog); _style_dialog(dialog)
	var picker = preload("res://scripts/ui/inventory_picker.gd").new(); picker.name = "Picker"; picker.catalog_mode = true; picker.multi_select = true; picker.initial_units = selected.keys(); dialog.add_child(picker)
	dialog.get_ok_button().hide(); dialog.get_cancel_button().hide()
	picker.confirm_requested.connect(func():
		selected.clear()
		for id in picker.selected_unit_ids(): selected[id] = true
		_refresh_unlock_cards(cards,selected); dialog.queue_free())
	picker.cancel_requested.connect(dialog.queue_free); dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered(Vector2i(get_viewport_rect().size * Vector2(0.92,0.84)))

func _import_project_icon(path: String) -> String:
	var image := Image.load_from_file(path)
	if image == null or image.is_empty(): return ""
	if maxi(image.get_width(),image.get_height()) > 1024:
		var scale := 1024.0 / maxi(image.get_width(),image.get_height()); image.resize(maxi(1,roundi(image.get_width()*scale)),maxi(1,roundi(image.get_height()*scale)),Image.INTERPOLATE_LANCZOS)
	var folder := "res://assets/ui/technology/"
	if DirAccess.make_dir_recursive_absolute(folder) != OK: return ""
	var stem := path.get_file().get_basename().validate_filename()
	var destination := folder + stem + ".png"; var number := 2
	while FileAccess.file_exists(destination): destination = folder + stem + "_%d.png" % number; number += 1
	if image.save_png(destination) != OK: return ""
	return destination
