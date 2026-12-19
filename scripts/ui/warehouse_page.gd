extends VBoxContainer
signal maintenance_requested(index: int)
const W = preload("res://scripts/ui/menu_widgets.gd")
var category := 1
var query: LineEdit
var grid: GridContainer
var summary: Label
var categories: HBoxContainer
func _ready() -> void:
	Session.ensure_hangar()
	add_theme_constant_override("separation",8)
	var heading := PanelContainer.new(); heading.name = "Heading"; heading.add_theme_stylebox_override("panel",W.style("204451","527b8b")); add_child(heading)
	var row := HBoxContainer.new(); row.name = "HeaderRow"; heading.add_child(row)
	var title := Label.new(); title.text = "仓库"; title.add_theme_font_size_override("font_size",20); title.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(title)
	var capacity := Label.new(); capacity.name = "Capacity"; row.add_child(capacity)
	categories = HBoxContainer.new(); categories.name = "Categories"; add_child(categories)
	for i in range(1,4):
		var button := Button.new(); button.text = ["单位","零件","道具","材料"][i]; button.name = "Category%d" % i; button.size_flags_horizontal = Control.SIZE_EXPAND_FILL; button.toggle_mode = true; categories.add_child(button)
		button.pressed.connect(func(): category = i; refresh())
	query = LineEdit.new(); query.name = "Search"; query.placeholder_text = "搜索仓库内容"; query.clear_button_enabled = true; add_child(query); query.text_changed.connect(func(_text): refresh())
	var scroll := ScrollContainer.new(); scroll.name = "Scroll"; scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL; scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; add_child(scroll); preload("res://scripts/ui/drag_scroll.gd").install(scroll)
	var centered := HBoxContainer.new(); centered.name = "CenteredRows"; centered.size_flags_horizontal = Control.SIZE_EXPAND_FILL; centered.add_theme_constant_override("separation", 0); scroll.add_child(centered)
	var left_space := Control.new(); left_space.custom_minimum_size.x = 8; left_space.size_flags_horizontal = Control.SIZE_FILL; centered.add_child(left_space)
	grid = GridContainer.new(); grid.name = "Grid"; grid.columns = 2; grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL; grid.add_theme_constant_override("h_separation",8); grid.add_theme_constant_override("v_separation",8); centered.add_child(grid)
	var right_space := Control.new(); right_space.custom_minimum_size.x = 18; right_space.size_flags_horizontal = Control.SIZE_FILL; centered.add_child(right_space)
	summary = Label.new(); summary.name = "Summary"; add_child(summary)
	refresh()
func refresh() -> void:
	get_node("Heading/HeaderRow/Capacity").text = ""
	for i in range(1,4): get_node("Categories/Category%d" % i).set_pressed_no_signal(i == category)
	W.clear(grid)
	if category == 1:
		var parts: Dictionary = Session.technology.get("parts",{})
		for id in parts:
			if not query.text.is_empty() and not str(id).to_lower().contains(query.text.to_lower()): continue
			var panel := PanelContainer.new(); panel.add_theme_stylebox_override("panel",W.style("102d39","527786"));panel.custom_minimum_size.y=70;grid.add_child(panel)
			var name := Label.new();name.text=str(id)+"  x"+str(parts[id]);name.add_theme_font_size_override("font_size",16);panel.add_child(name)
		if grid.get_child_count()==0:
			var empty:=Label.new();empty.text="目前没有已持有的零件";grid.add_child(empty)
		summary.text="已持有零件 %d 种" % parts.size()
	elif category == 3:
		for spec in [["credits","资金","res://assets/ui/resources/credits.svg"],["materials","物资","res://assets/ui/resources/materials.svg"]]:
			if not query.text.is_empty() and not (str(spec[1]) + tr(str(spec[1]))).to_lower().contains(query.text.to_lower()): continue
			var amount := int(Session.technology.get("resources",{}).get(spec[0],0))
			var panel := PanelContainer.new(); panel.add_theme_stylebox_override("panel",W.style("102d39","527786")); panel.custom_minimum_size.y = 88; grid.add_child(panel)
			var row := HBoxContainer.new(); panel.add_child(row); var image: TextureRect = W.icon(spec[2],Vector2(44,44)); row.add_child(image)
			var text := Label.new(); text.text = str(spec[1]) + "\n持有 " + str(amount); text.add_theme_font_size_override("font_size",16); row.add_child(text)
		summary.text = "账户资源随存档保存"
	else:
		var empty := Label.new(); empty.text = "目前没有已持有的" + (["","零件","道具"][category]); empty.add_theme_font_size_override("font_size",17); grid.add_child(empty)
		summary.text = "后续获取的" + (["","零件","道具"][category]) + "将在这里显示"