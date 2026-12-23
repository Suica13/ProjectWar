extends VBoxContainer
signal selection_changed(index: int)
signal confirm_requested
signal cancel_requested
signal remove_requested
const W = preload("res://scripts/ui/menu_widgets.gd")
var selected := -1
var catalog_mode := false
var multi_select := false
var selected_indices: Dictionary = {}
var initial_units: Array = []
var page_index := 0
var page_label: Label
var previous_page: Button
var next_page: Button
var configs: Array = []
var cards: Dictionary = {}
var pooled: Dictionary = {}
var grid: GridContainer
var search: LineEdit
var faction: OptionButton
var role: OptionButton
var era: OptionButton
var wip_mode: OptionButton
var wip: CheckBox
var terrain: OptionButton
var confirm_button: Button
var remove_button: Button
var count_label: Label
var empty_label: Label
func _ready():
	Session.ensure_hangar()
	configs = Catalog.entries.map(func(entry): return Session.default_config(str(entry.id))) if catalog_mode else Session.hangar_units
	for i in range(configs.size()):
		if str(configs[i].unit) in initial_units: selected_indices[i] = true
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	var heading := _panel(self, "204451"); var title := Label.new(); title.text = "选择解锁单位（可多选）" if multi_select else "+ 添加已持有单位" if catalog_mode else "↻  更换编组单位"; title.add_theme_font_size_override("font_size", 18); title.size_flags_horizontal = Control.SIZE_EXPAND_FILL; heading.add_child(title)
	wip = CheckBox.new(); wip.name = "WIP"; wip.text = "显示 WIP"; wip.visible = OS.has_feature("editor"); heading.add_child(wip); wip.toggled.connect(func(_value): page_index = 0; refresh())
	if catalog_mode:
		wip.hide(); wip_mode = OptionButton.new(); wip_mode.name = "WIPFilter"; heading.add_child(wip_mode)
		for text in ["非 WIP 单位","WIP 单位","全部单位"]: wip_mode.add_item(text)
		wip_mode.item_selected.connect(func(_value): page_index = 0; refresh())
	var close := Button.new(); close.name = "Close"; close.text = "×"; close.custom_minimum_size = Vector2(34,30); close.add_theme_stylebox_override("normal", W.style("853c48", "bb6571")); close.add_theme_stylebox_override("hover", W.style("a34b59", "e18b97")); close.add_theme_stylebox_override("pressed", W.style("632b36", "bb6571")); close.add_theme_color_override("font_color", Color("fff0f2")); heading.add_child(close); close.pressed.connect(func(): cancel_requested.emit())
	var filters := _panel(self, "0b2631")
	search = LineEdit.new(); search.name = "Search"; search.placeholder_text = "搜索单位名称 / 编号"; search.clear_button_enabled = true; search.size_flags_horizontal = Control.SIZE_EXPAND_FILL; search.custom_minimum_size = Vector2(200,40); filters.add_child(search)
	faction = OptionButton.new(); faction.name = "Faction"; filters.add_child(faction)
	for entry in preload("res://scripts/core/faction_rules.gd").options(): faction.add_item(entry.name); faction.set_item_metadata(faction.item_count - 1, entry.id)
	role = OptionButton.new(); role.name = "Role"; filters.add_child(role)
	for text in ["全部属性", "突击", "泛用", "支援", "一般"]: role.add_item(text)
	terrain = OptionButton.new(); terrain.name = "Terrain"; filters.add_child(terrain)
	for text in ["全部适性", "地面适性", "宇宙适性", "地宇双适性"]: terrain.add_item(text)
	era = OptionButton.new(); era.name = "Era"; filters.add_child(era); preload("res://scripts/ui/unit_filters.gd").fill_eras(era)
	for filter in [faction, role, terrain, era]:
		filter.custom_minimum_size = Vector2(105,40); filter.add_theme_stylebox_override("normal", W.frame("StripPanel")); filter.item_selected.connect(func(_value): page_index = 0; refresh())
	search.text_changed.connect(func(_value): page_index = 0; refresh())
	var list_frame := PanelContainer.new(); list_frame.name = "UnitsFrame"; list_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL; list_frame.add_theme_stylebox_override("panel", W.frame("InsetPanel")); add_child(list_frame)
	var list_column := VBoxContainer.new(); list_frame.add_child(list_column)
	empty_label = Label.new(); empty_label.text = "没有符合筛选条件的单位"; empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; list_column.add_child(empty_label)
	var scroll := ScrollContainer.new(); scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL; scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER; list_column.add_child(scroll)
	preload("res://scripts/ui/drag_scroll.gd").install(scroll)
	var centered := HBoxContainer.new(); centered.name = "CenteredRows"; centered.size_flags_horizontal = Control.SIZE_EXPAND_FILL; centered.add_theme_constant_override("separation", 0); scroll.add_child(centered)
	var left_space := Control.new(); left_space.custom_minimum_size.x = 2; left_space.size_flags_horizontal = Control.SIZE_FILL; centered.add_child(left_space)
	grid = GridContainer.new(); grid.columns = 1; grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL; grid.add_theme_constant_override("h_separation", 4); grid.add_theme_constant_override("v_separation", 5); centered.add_child(grid)
	var right_space := Control.new(); right_space.custom_minimum_size.x = 10; right_space.size_flags_horizontal = Control.SIZE_FILL; centered.add_child(right_space)
	scroll.resized.connect(func():
		var gap := grid.get_theme_constant("h_separation")
		var available := scroll.size.x - left_space.custom_minimum_size.x - right_space.custom_minimum_size.x - scroll.get_v_scroll_bar().get_combined_minimum_size().x
		grid.columns = clampi(int((available + gap) / (preload("res://scripts/ui/inventory_unit_card.gd").CARD_WIDTH + gap)), 1, 6))
	var footer := _panel(self, "15333e")
	remove_button = Button.new(); remove_button.name = "RemoveUnit"; remove_button.text = "⊖ 移除编组单位"; remove_button.custom_minimum_size = Vector2(130,42); remove_button.add_theme_stylebox_override("normal", W.style("44343d", "8d6670")); remove_button.add_theme_color_override("font_color", Color("e6b5bc")); footer.add_child(remove_button); remove_button.pressed.connect(func(): remove_requested.emit())
	count_label = Label.new(); count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL; count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; count_label.add_theme_font_size_override("font_size", 12); footer.add_child(count_label)
	if catalog_mode:
		previous_page = Button.new(); previous_page.text = "‹"; footer.add_child(previous_page); previous_page.pressed.connect(func(): page_index -= 1; refresh())
		page_label = Label.new(); footer.add_child(page_label)
		next_page = Button.new(); next_page.text = "›"; footer.add_child(next_page); next_page.pressed.connect(func(): page_index += 1; refresh())
	var cancel := Button.new(); cancel.name = "Cancel"; cancel.text = "取消"; cancel.custom_minimum_size = Vector2(90,42); cancel.add_theme_stylebox_override("normal", W.frame("StripPanel")); footer.add_child(cancel); cancel.pressed.connect(func(): cancel_requested.emit())
	confirm_button = Button.new(); confirm_button.name = "Confirm"; confirm_button.text = "确认"; confirm_button.custom_minimum_size = Vector2(110,42); confirm_button.disabled = true; confirm_button.add_theme_stylebox_override("normal", W.style("19566a", "78bdd2")); footer.add_child(confirm_button); confirm_button.pressed.connect(func(): confirm_requested.emit())

	remove_button.visible = not catalog_mode
	refresh()
func reopen():
	configs = Session.hangar_units
	selected = -1
	search.text = ""
	for filter in [role,terrain,era,faction]: filter.select(0)
	wip.set_pressed_no_signal(false)
	grid.get_parent().get_parent().scroll_vertical = 0
	refresh()

func refresh():
	cards.clear()
	for i in pooled.keys():
		if i >= configs.size():
			pooled[i].hide()
			pooled[i].queue_free()
			pooled.erase(i)
	var matches: Array[int] = []
	for i in range(configs.size()):
		var config: Dictionary = configs[i]
		var entry: Dictionary = Catalog.index.get(str(config.unit), {})
		if catalog_mode:
			if wip_mode.selected == 0 and entry.get("wip",false) or wip_mode.selected == 1 and not entry.get("wip",false): continue
		elif entry.get("wip", false) and not (wip.visible and wip.button_pressed): continue
		if not preload("res://scripts/ui/unit_filters.gd").matches_era(entry,era): continue
		if not search.text.is_empty() and not (str(entry.get("name", "")) + tr(str(entry.get("name", ""))) + str(config.unit) + "#%03d" % (i + 1)).to_lower().contains(search.text.to_lower()): continue
		if not preload("res://scripts/core/faction_rules.gd").matches(entry.get("tags", []), str(faction.get_selected_metadata())): continue
		if role.selected > 0 or terrain.selected > 0:
			var model := preload("res://scripts/ui/inventory_unit_card.gd").summary(config)
			if role.selected > 0 and model.unit.get("combatRole", "normal") != ["", "raid", "general", "support", "normal"][role.selected]: continue
			var adaptability: Dictionary = model.unit.stats.get("adaptability", {})
			var ground := float(adaptability.get("ground",0)) >= 90 or float(adaptability.get("air",0)) >= 90
			var space := float(adaptability.get("space",0)) >= 90
			if terrain.selected == 1 and not ground or terrain.selected == 2 and not space or terrain.selected == 3 and not (ground and space): continue
		matches.append(i)
	var page_count := maxi(1, ceili(matches.size() / 12.0)) if catalog_mode else 1
	page_index = clampi(page_index,0,page_count - 1)
	if catalog_mode:
		previous_page.disabled = page_index == 0; next_page.disabled = page_index >= page_count - 1; page_label.text = "%d / %d" % [page_index + 1,page_count]
	var visible_matches: Array = matches.slice(page_index * 12, (page_index + 1) * 12) if catalog_mode else matches
	for i in visible_matches:
		var card = pooled.get(i)
		if card == null:
			card = preload("res://scripts/ui/inventory_unit_card.gd").new()
			card.inventory_index = i
			if catalog_mode: card.configuration = configs[i]; card.show_pilot = false
			grid.add_child(card)
			pooled[i] = card
			card.pressed.connect(select.bind(i))
		else:
			card.refresh_data()
			card.show()
		cards[i] = card
	for i in pooled:
		if not cards.has(i): pooled[i].hide()
	# Catalog pages can be visited in arbitrary order.
	if catalog_mode:
		for pos in visible_matches.size():
			grid.move_child(cards[visible_matches[pos]],pos)
	count_label.text = ("可选单位 %d / %d" if catalog_mode else "持有单位 %d / %d") % [matches.size(), configs.size()]
	if multi_select: count_label.text += " · 已选 %d" % selected_indices.size()
	empty_label.visible = cards.is_empty()
	if not multi_select and not cards.has(selected):
		selected = -1; confirm_button.disabled = true; selection_changed.emit(-1)
	if multi_select: confirm_button.disabled = false
	highlight()
func select(index: int):
	if multi_select:
		if selected_indices.has(index): selected_indices.erase(index)
		else: selected_indices[index] = true
		refresh(); selection_changed.emit(index); return
	selected = index; confirm_button.disabled = index < 0; highlight(); selection_changed.emit(index)
func selected_unit_ids() -> Array:
	return selected_indices.keys().map(func(index): return str(configs[index].unit))
func highlight():
	for i in cards:
		var active: bool = selected_indices.has(i) if multi_select else i == selected
		W.select_card(cards[i], active)

func _panel(parent: Node, color: String) -> HBoxContainer:
	var frame := PanelContainer.new(); frame.add_theme_stylebox_override("panel", W.style(color, "426778")); parent.add_child(frame)
	var row := HBoxContainer.new(); row.add_theme_constant_override("separation", 8); frame.add_child(row); return row
