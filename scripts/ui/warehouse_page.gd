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
	categories = $Categories
	for i in range(1,4):
		categories.get_node("Category%d" % i).pressed.connect(func(): category = i; refresh())
	query = $Search
	query.text_changed.connect(func(_text): refresh())
	grid = $Scroll/Content/Grid
	summary = $Heading/HeaderRow/Capacity
	preload("res://scripts/ui/drag_scroll.gd").install($Scroll)
	refresh()
func refresh() -> void:
	for i in range(1,4): get_node("Categories/Category%d" % i).set_pressed_no_signal(i == category)
	W.clear(grid)
	if category == 1:
		var parts: Dictionary = Session.technology.get("parts",{})
		for id in parts:
			if not query.text.is_empty() and not str(id).to_lower().contains(query.text.to_lower()): continue
			var panel := PanelContainer.new(); panel.theme_type_variation = &"ListPanel";panel.custom_minimum_size.y=70;grid.add_child(panel)
			var name := Label.new();name.text=str(id)+"  x"+str(parts[id]);name.add_theme_font_size_override("font_size",16);panel.add_child(name)
		if grid.get_child_count()==0:
			var empty:=Label.new();empty.text="目前没有已持有的零件";grid.add_child(empty)
		summary.text="已持有零件 %d 种" % parts.size()
	elif category == 3:
		for spec in [["credits","资金","res://assets/ui/resources/credits.svg"],["materials","物资","res://assets/ui/resources/materials.svg"]]:
			if not query.text.is_empty() and not (str(spec[1]) + tr(str(spec[1]))).to_lower().contains(query.text.to_lower()): continue
			var amount := int(Session.technology.get("resources",{}).get(spec[0],0))
			var panel := PanelContainer.new(); panel.theme_type_variation = &"ListPanel"; panel.custom_minimum_size.y = 88; grid.add_child(panel)
			var row := HBoxContainer.new(); panel.add_child(row); var image: TextureRect = W.icon(spec[2],Vector2(44,44)); row.add_child(image)
			var text := Label.new(); text.text = str(spec[1]) + "\n持有 " + str(amount); text.add_theme_font_size_override("font_size",16); row.add_child(text)
		summary.text = "账户资源随存档保存"
	else:
		var empty := Label.new(); empty.text = "目前没有已持有的" + (["","零件","道具"][category]); empty.add_theme_font_size_override("font_size",17); grid.add_child(empty)
		summary.text = "后续获取的" + (["","零件","道具"][category]) + "将在这里显示"