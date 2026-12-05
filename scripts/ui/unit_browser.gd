extends VBoxContainer
signal unit_selected(id)
signal customize_requested(id)
const Stats = preload("res://scripts/ui/unit_statistics.gd")
var faction := ""
var formation_mode := false
var era := ""
var kind := ""
var sorting := 0
var query := ""
var row_scene = preload("res://scenes/main_menu/components/unit_row.tscn")

func _ready() -> void:
	var popup = $Filters/Faction.get_popup()
	popup.add_theme_stylebox_override("panel", preload("res://scripts/ui/menu_widgets.gd").style("0c1c26", "557887"))
	popup.add_theme_stylebox_override("hover", preload("res://scripts/ui/menu_widgets.gd").style("154052", "6cd5ec"))
	popup.add_theme_color_override("font_color", Color("d9edf7"))
	popup.add_theme_constant_override("v_separation", 14)
	for choice in preload("res://scripts/core/faction_rules.gd").options():
		$Filters/Faction.add_item(choice.name); $Filters/Faction.set_item_metadata($Filters/Faction.item_count - 1, choice.id)
	for title in ["全部年代", "UC_0079_T1"]: $Filters/Era.add_item(title)
	for title in ["全部属性", "泛用", "突击", "支援", "机动战士", "车辆", "飞机", "舰船"]: $Filters/Kind.add_item(title)
	for title in ["库存顺序", "COST 从低到高", "COST 从高到低", "名称"]: $Filters/Sort.add_item(title)
	$Search.text_changed.connect(func(value): query = value; refresh())
	$Filters/Faction.item_selected.connect(func(index): faction = str($Filters/Faction.get_item_metadata(index)); refresh())
	$Filters/Kind.item_selected.connect(func(index): kind = ["", "general", "raid", "support", "mech", "tank", "aircraft", "ship"][index]; refresh())
	$Filters/Sort.item_selected.connect(func(index): sorting = index; refresh())
	refresh()

func refresh() -> void:
	for child in $Scroll/Rows.get_children():
		$Scroll/Rows.remove_child(child)
		child.queue_free()
	var entries: Array = Catalog.list_units(faction, query).filter(func(item): return kind.is_empty() or item.vehicle == kind or Stats.menu_data().units[item.id].role == kind)
	if sorting == 1: entries.sort_custom(func(a, b): return a.cost < b.cost)
	elif sorting == 2: entries.sort_custom(func(a, b): return a.cost > b.cost)
	elif sorting == 3: entries.sort_custom(func(a, b): return str(a.name) < str(b.name))
	$Title.text = "单位列表 · 0079T1     %d / %d" % [entries.size(), Catalog.entries.size()]
	for entry in entries:
		var row = row_scene.instantiate()
		$Scroll/Rows.add_child(row)
		row.get_node("Row/Info/Title").text = str(entry.name) + ("  [原作 WIP]" if entry.get("wip", false) else "")
		var meta: Dictionary = Stats.menu_data().units[entry.id]
		var role_name: String = {"general":"泛用", "raid":"突击", "support":"支援"}.get(meta.role, "一般")
		row.get_node("Row/Info/Tags").text = " · ".join(meta.labels) + " · " + role_name
		row.get_node("Row/Info/Cost").text = "COST %d · 再出击 %ds" % [entry.kits[0].cost, int(entry.kits[0].cost) / 5]
		row.get_node("Row/Info/Equipment").text = str(meta.equipment)
		var terrain: Dictionary = meta.adaptability
		row.get_node("Row/Info/Cost").text += " · " + ("地面 " if float(terrain.get("ground", 0)) >= 90 else "") + ("宇宙" if float(terrain.get("space", 0)) >= 90 else "")
		if not str(entry.icon).is_empty(): row.get_node("Row/Icon").texture = load(entry.icon)
		row.get_node("Row/Actions/Assign").visible = not formation_mode
		var icon: TextureRect = row.get_node("Row/Icon")
		icon.set_script(preload("res://scripts/ui/unit_drag.gd")); icon.unit_id = entry.id; icon.mouse_filter = Control.MOUSE_FILTER_STOP
		row.get_node("Row/Actions/Assign").pressed.connect(func(): unit_selected.emit(entry.id))
		row.get_node("Row/Actions/Customize").pressed.connect(func(): customize_requested.emit(entry.id))
