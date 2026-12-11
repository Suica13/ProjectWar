extends VBoxContainer
signal customize_requested(index: int)
signal unit_selected(index: int)
const Card = preload("res://scripts/ui/unit_roster_card.gd")
var selection_mode := false
var page := 0
var query := ""
var filtered: Array[int] = []
var grid: GridContainer
var page_label: Label
var previous: Button
var next: Button
var add_button: Button
func _ready() -> void:
	Session.ensure_hangar()
	size_flags_horizontal = Control.SIZE_EXPAND_FILL; size_flags_vertical = Control.SIZE_EXPAND_FILL
	var header := HBoxContainer.new(); header.name = "Header"; add_child(header)
	var title := Label.new(); title.text = "选择格纳库单位" if selection_mode else "格纳库"; header.add_child(title)
	var search := LineEdit.new(); search.name = "Search"; search.placeholder_text = "搜索单位名称 / 编号"; search.size_flags_horizontal = Control.SIZE_EXPAND_FILL; header.add_child(search)
	search.text_changed.connect(func(value): query = value; page = 0; refresh())
	grid = GridContainer.new(); grid.name = "Cards"; grid.columns = 4; grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10); grid.add_theme_constant_override("v_separation", 10); add_child(grid)
	var footer := HBoxContainer.new(); footer.name = "Footer"; add_child(footer)
	previous = Button.new(); previous.text = "上一页"; footer.add_child(previous); previous.pressed.connect(func(): page -= 1; refresh())
	page_label = Label.new(); page_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL; page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; footer.add_child(page_label)
	next = Button.new(); next.text = "下一页"; footer.add_child(next); next.pressed.connect(func(): page += 1; refresh())
	add_button = Button.new(); add_button.name = "AddUnit"; add_button.text = "添加新单位"; add_button.visible = OS.has_feature("editor") and not selection_mode; footer.add_child(add_button); add_button.pressed.connect(_add_dialog)
	refresh()
func refresh() -> void:
	if not is_instance_valid(grid): return
	filtered.clear()
	for index in range(Session.hangar_units.size()):
		var config: Dictionary = Session.hangar_units[index]
		var entry: Dictionary = Catalog.index.get(str(config.unit), {})
		if query.is_empty() or (str(entry.get("name", "")) + str(config.unit)).to_lower().contains(query.to_lower()): filtered.append(index)
	var pages := maxi(1, ceili(filtered.size() / 8.0)); page = clampi(page, 0, pages - 1)
	for child in grid.get_children(): grid.remove_child(child); child.queue_free()
	for offset in range(8):
		var position := page * 8 + offset
		if position >= filtered.size():
			var empty := Control.new(); empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL; empty.size_flags_vertical = Control.SIZE_EXPAND_FILL; grid.add_child(empty); continue
		var index: int = filtered[position]
		var card := Card.new(); card.mode = "simple" if selection_mode else "hangar"; grid.add_child(card); card.configure(Session.hangar_units[index])
		card.customize_requested.connect(func(): customize_requested.emit(index))
		card.replace_requested.connect(func(): unit_selected.emit(index))
	page_label.text = "%d / %d 页 · %d 台" % [page + 1, pages, filtered.size()]
	previous.disabled = page == 0; next.disabled = page == pages - 1
func _add_dialog() -> void:
	if not OS.has_feature("editor"): return
	var dialog := ConfirmationDialog.new(); dialog.title = "添加格纳库单位"; dialog.min_size = Vector2i(440, 160); add_child(dialog)
	var column := VBoxContainer.new(); dialog.add_child(column)
	var search := LineEdit.new(); search.placeholder_text = "搜索单位名称 / 编号"; column.add_child(search)
	var picker := OptionButton.new(); column.add_child(picker)
	var populate := func(value: String):
		picker.clear()
		for entry in Catalog.entries:
			if not value.is_empty() and not (str(entry.name) + str(entry.id)).to_lower().contains(value.to_lower()): continue
			picker.add_item(str(entry.name) + " · " + str(entry.id)); picker.set_item_metadata(picker.item_count - 1, str(entry.id))
		dialog.get_ok_button().disabled = picker.item_count == 0
	search.text_changed.connect(populate); populate.call("")
	dialog.confirmed.connect(func():
		if picker.selected >= 0:
			Session.add_hangar_unit(str(picker.get_item_metadata(picker.selected))); query = ""; get_node("Header/Search").text = ""
			page = ceili(Session.hangar_units.size() / 8.0) - 1; refresh()
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free); dialog.popup_centered()
