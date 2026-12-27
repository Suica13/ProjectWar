extends VBoxContainer
signal unit_selected(id)
signal customize_requested(id)
const Stats = preload("res://scripts/ui/unit_statistics.gd")
var faction := ""
var formation_mode := false
const Filters = preload("res://scripts/ui/unit_filters.gd")
var kind := ""
var sorting := 0
var query := ""
var row_cache: Dictionary = {}
var pending: Array = []
var pending_index := 0
var loading := false
var row_scene = preload("res://scenes/main_menu/components/unit_row.tscn")
var touch_scroll_index := -1
var touch_scroll_start := Vector2.ZERO
var touch_scroll_last := Vector2.ZERO
var touch_scroll_moved := false
var touch_scroll_button: Button

func _touch_hits(control: Control, viewport_position: Vector2) -> bool:
	var local_point: Vector2 = control.get_global_transform_with_canvas().affine_inverse() * viewport_position
	return Rect2(Vector2.ZERO, control.size).has_point(local_point)

func _input(event: InputEvent) -> void:
	# Godot's desktop touch emulation does not always scroll through nested card controls.
	# Handle touch only inside this list, leaving portrait gestures for unit dragging.
	if not is_visible_in_tree(): return
	if event is InputEventScreenTouch:
		if event.pressed:
			if touch_scroll_index >= 0 or not _touch_hits($Scroll, event.position): return
			touch_scroll_button = null
			for row in $Scroll/Rows.get_children():
				if not row.visible: continue
				if _touch_hits(row.get_node("Row/Icon"), event.position): return
				for button in row.get_node("Row/Actions").get_children():
					if button.visible and not button.disabled and _touch_hits(button, event.position): touch_scroll_button = button
			touch_scroll_index = event.index
			touch_scroll_start = event.position
			touch_scroll_last = event.position
			touch_scroll_moved = false
		elif event.index == touch_scroll_index:
			if touch_scroll_moved: get_viewport().set_input_as_handled()
			if is_instance_valid(touch_scroll_button): touch_scroll_button.set_deferred("disabled", false)
			touch_scroll_button = null
			touch_scroll_index = -1
	elif event is InputEventScreenDrag and event.index == touch_scroll_index:
		if not touch_scroll_moved and touch_scroll_start.distance_to(event.position) < 8.0: return
		touch_scroll_moved = true
		if is_instance_valid(touch_scroll_button): touch_scroll_button.disabled = true
		var inverse: Transform2D = $Scroll.get_global_transform_with_canvas().affine_inverse()
		var delta_y: float = (inverse * event.position).y - (inverse * touch_scroll_last).y
		$Scroll.scroll_vertical = maxi(0, $Scroll.scroll_vertical - roundi(delta_y))
		touch_scroll_last = event.position
		get_viewport().set_input_as_handled()


func _ready() -> void:
	var popup = $Filters/Faction.get_popup()
	popup.add_theme_color_override("font_color", Color("d9edf7"))
	popup.add_theme_constant_override("v_separation", 14)
	for choice in preload("res://scripts/core/faction_rules.gd").options():
		$Filters/Faction.add_item(choice.name); $Filters/Faction.set_item_metadata($Filters/Faction.item_count - 1, choice.id)
	Filters.fill_eras($Filters/Era)
	$Filters/Era.item_selected.connect(func(_index): refresh())
	for title in ["全部属性", "泛用", "突击", "支援", "机动战士", "车辆", "固定武装车辆", "飞机", "舰船"]: $Filters/Kind.add_item(title)
	for title in ["库存顺序", "COST 从低到高", "COST 从高到低", "名称"]: $Filters/Sort.add_item(title)
	$Search.text_changed.connect(func(value): query = value; refresh())
	$Filters/Faction.item_selected.connect(func(index): faction = str($Filters/Faction.get_item_metadata(index)); refresh())
	$Filters/Kind.item_selected.connect(func(index): kind = ["", "general", "raid", "support", "mech", "tank", "fixed_tank", "aircraft", "ship"][index]; refresh())
	$Filters/Sort.item_selected.connect(func(index): sorting = index; refresh())
	resized.connect(_layout_rows)
	refresh()

func _layout_rows() -> void:
	$Filters.columns = 4 if size.x >= 800 else 2
	$Scroll/Rows.columns = 2 if size.x >= 620 else 1

func _vehicle_kind(item: Dictionary) -> String:
	if item.vehicle == "tank" and kind in ["tank", "fixed_tank"]:
		var base: Dictionary = Catalog.definition(item.id).data.variants[0].unit
		if preload("res://scripts/core/vehicle_rig_adapter.gd").fixed_gun(base): return "fixed_tank"
	return item.vehicle

func refresh() -> void:
	for child in $Scroll/Rows.get_children():
		child.hide(); child.process_mode = Node.PROCESS_MODE_DISABLED
	var entries: Array = Catalog.list_units(faction, query).filter(func(item): return Filters.matches_era(item, $Filters/Era) and (kind.is_empty() or _vehicle_kind(item) == kind or Stats.unit_meta(str(item.id)).role == kind))
	if sorting == 1: entries.sort_custom(func(a, b): return a.cost < b.cost)
	elif sorting == 2: entries.sort_custom(func(a, b): return a.cost > b.cost)
	elif sorting == 3: entries.sort_custom(func(a, b): return tr(str(a.name)) < tr(str(b.name)))
	$Title.text = tr("单位列表") + "     %d / %d" % [entries.size(), Catalog.entries.size()]
	_layout_rows()
	pending = entries; pending_index = 0; loading = true
	_process(0)

func _process(_delta: float) -> void:
	if not loading or not is_visible_in_tree(): return
	var deadline := Time.get_ticks_usec() + 3000
	while pending_index < pending.size():
		var entry = pending[pending_index]
		pending_index += 1
		if row_cache.has(entry.id):
			var existing: Control = row_cache[entry.id]
			existing.show(); existing.process_mode = Node.PROCESS_MODE_INHERIT
			$Scroll/Rows.move_child(existing, pending_index - 1)
			existing.get_node("Row/Actions/Assign").visible = true
		else:
			_create_row(entry)
		if Time.get_ticks_usec() >= deadline: break
	loading = pending_index < pending.size()

func _create_row(entry) -> void:
	var row = row_scene.instantiate()
	row_cache[entry.id] = row
	$Scroll/Rows.add_child(row)
	$Scroll/Rows.move_child(row, pending_index - 1)
	row.get_node("Row/Info/Title").text = str(entry.name) + ("  [原作 WIP]" if entry.get("wip", false) else "")
	var meta: Dictionary = Stats.unit_meta(str(entry.id))
	var role_name: String = {"general":"泛用", "raid":"突击", "support":"支援"}.get(meta.role, "一般")
	var tags = row.get_node("Row/Info/Tags")
	tags.set_script(preload("res://scripts/ui/tag_strip.gd")); tags.labels = meta.labels + [role_name]; tags.custom_minimum_size.y = 18; tags.queue_redraw()
	row.get_node("Row/Info/Cost").text = "⬡ %d  ◷ %ds" % [entry.get("cost",entry.kits[0].cost), int(entry.get("cost",entry.kits[0].cost)) / 5]
	row.get_node("Row/Info/Equipment").text = str(meta.equipment)
	var terrain: Dictionary = meta.adaptability
	_style_row(row, meta.role, terrain)
	if not str(entry.icon).is_empty(): row.get_node("Row/Icon").texture = preload("res://scripts/rendering/unit_texture_atlas.gd").texture(entry.icon)
	row.get_node("Row/Actions/Assign").visible = true
	var icon: TextureRect = row.get_node("Row/Icon")
	preload("res://scripts/ui/unit_portrait_frame.gd").apply(icon)
	icon.set_script(preload("res://scripts/ui/unit_drag.gd")); icon.unit_id = entry.id; icon.mouse_filter = Control.MOUSE_FILTER_STOP
	row.get_node("Row/Actions/Assign").text = "查看"
	row.get_node("Row/Actions/Customize").hide()
	row.get_node("Row/Actions/Assign").pressed.connect(func(): unit_selected.emit(entry.id))
	row.get_node("Row/Actions/Customize").pressed.connect(func(): customize_requested.emit(entry.id))

func _style_row(row, role:String, terrain:Dictionary) -> void:
	var widgets=preload("res://scripts/ui/menu_widgets.gd")
	var style=widgets.frame("ListPanel");style.set_content_margin_all(6);row.add_theme_stylebox_override("panel",style)
	var info=row.get_node("Row/Info");info.add_theme_constant_override("separation",3)
	var title=info.get_node("Title");var cost=info.get_node("Cost")
	var heading:=HBoxContainer.new();heading.mouse_filter=Control.MOUSE_FILTER_IGNORE;info.add_child(heading);info.move_child(heading,0)
	var badge=preload("res://scripts/ui/role_badge.gd").new();badge.role=role;badge.custom_minimum_size=Vector2(19,19);badge.mouse_filter=Control.MOUSE_FILTER_IGNORE;heading.add_child(badge)
	title.reparent(heading);title.size_flags_horizontal=Control.SIZE_EXPAND_FILL;title.font_size=13
	cost.reparent(heading);cost.add_theme_font_size_override("font_size",10);cost.add_theme_color_override("font_color",Color("ffe09a"));cost.add_theme_stylebox_override("normal",widgets.style("10232c","8ca0a0"))
	var equipment=info.get_node("Equipment");equipment.font_size=11
	var footer:=HBoxContainer.new();footer.mouse_filter=Control.MOUSE_FILTER_IGNORE;info.add_child(footer)
	var badges=preload("res://scripts/ui/tag_strip.gd").new();badges.terrain=true;badges.custom_minimum_size=Vector2(78,18);badges.mouse_filter=Control.MOUSE_FILTER_IGNORE
	badges.labels=["\u5730\u9762", "\u5b87\u5b99"]
	badges.terrain_values=[float(terrain.get("ground",terrain.get("air",0))),float(terrain.get("space",0))]
	footer.add_child(badges);equipment.reparent(footer);equipment.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	row.get_node("Row/Icon").custom_minimum_size=Vector2(58,58)
