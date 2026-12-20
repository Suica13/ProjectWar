extends Control
## A draft stays local until Save. The preview uses the same nodes and dimensions as combat.
const Layout = preload("res://scripts/ui/touch_layout.gd")
const Widgets = preload("res://scripts/ui/menu_widgets.gd")
const HUD = preload("res://scenes/battle/pages/battle_hud.tscn")
var surface := Control.new()
var canvas := Control.new()
var outline := Control.new()
var picker := OptionButton.new()
var selected := "fire"
var layout: Layout
var scale_slider := HSlider.new()
var opacity_slider := HSlider.new()
var size_value := Label.new()
var alpha_value := Label.new()
var pointer := -1
var grab_offset := Vector2.ZERO
var last_position := Vector2.ZERO
var notice := Label.new()
var reserved := {}

func _button(row: Control, title: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size = Vector2(116,46)
	button.pressed.connect(callback)
	row.add_child(button)

func _slider(row: Control, title: String, slider: HSlider, minimum: int, maximum: int, value: Label, prop: String) -> void:
	var label := Label.new()
	label.text = title
	row.add_child(label)
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = 1
	slider.size_flags_horizontal = SIZE_EXPAND_FILL
	slider.custom_minimum_size = Vector2(100,48)
	slider.value_changed.connect(func(amount): _change(prop,amount*0.01))
	row.add_child(slider)
	value.custom_minimum_size.x = 70
	value.modulate = Color("85f5ff")
	row.add_child(value)

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	z_index = 110
	var panel := PanelContainer.new()
	add_child(panel)
	panel.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	panel.add_theme_stylebox_override("panel",Widgets.style("071e28","487988"))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",10)
	panel.add_child(column)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation",10)
	column.add_child(top)
	var heading := Label.new()
	heading.text = "触控布局"
	heading.add_theme_font_size_override("font_size",23)
	top.add_child(heading)
	picker.custom_minimum_size = Vector2(220,46)
	for key in Layout.LABELS: picker.add_item(Layout.LABELS[key])
	picker.item_selected.connect(func(index): _select(Layout.LABELS.keys()[index]))
	top.add_child(picker)
	notice.size_flags_horizontal = SIZE_EXPAND_FILL
	notice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notice.modulate = Color("b2dfe8")
	top.add_child(notice)
	_button(top,"全部重置",func(): layout.options.clear();layout.apply();_select(selected))
	_button(top,"取消",queue_free)
	_button(top,"保存布局",_save)
	surface.size_flags_vertical = SIZE_EXPAND_FILL
	surface.clip_contents = true
	column.add_child(surface)
	surface.add_child(canvas)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation",14)
	column.add_child(bottom)
	_slider(bottom,"尺寸",scale_slider,60,180,size_value,"scale")
	_slider(bottom,"不透明度",opacity_slider,15,100,alpha_value,"alpha")
	_button(bottom,"重置此键",func(): layout.options.erase(selected);layout.place(selected);_select(selected))
	# Only mount touch controls. Do not start battle, networking or chat in settings.
	var source := HUD.instantiate()
	for path in ["MobileControls","MobileMapTools","ChatToggle","PauseButton","ScoreButton"]:
		var part: Control = source.get_node(path)
		for child in part.find_children("*","",true,false):
			if child.owner == source: child.owner = null
		part.owner = null
		source.remove_child(part)
		canvas.add_child(part)
		part.show()
	for path in ["Radar","Vitals","WeaponBar/Secondary","WeaponBar/Primary"]:
		var part: Control = source.get_node(path)
		var extent := Vector2(part.offset_right-part.offset_left,part.offset_bottom-part.offset_top)
		var anchor := Vector2(part.anchor_left,part.anchor_top)
		var offset := Vector2(part.offset_left,part.offset_top)
		if part.get_parent() != source:
			var bar: Control = part.get_parent()
			# Off-tree controls have not resolved their parent anchors yet.
			var origin := Vector2(bar.offset_left,bar.offset_top)
			var bar_extent := Vector2(bar.offset_right,bar.offset_bottom) - origin
			offset += origin + anchor * bar_extent
			extent += (Vector2(part.anchor_right,part.anchor_bottom) - anchor) * bar_extent
			anchor = Vector2(bar.anchor_left,bar.anchor_top)
		reserved[path] = [anchor,offset,extent]
	source.free()
	canvas.get_node("PauseButton").use_touch_style(true)
	canvas.get_node("MobileControls/aim").show()
	canvas.add_child(outline)
	_ignore_input(canvas)
	layout = Layout.new(canvas)
	layout.load_options(Session.settings.touchLayout)
	canvas.draw.connect(_background)
	outline.draw.connect(_outline)
	surface.gui_input.connect(_drag)
	surface.resized.connect(_fit)
	_fit.call_deferred()

func _ignore_input(node: Node) -> void:
	if node is Control:
		node.mouse_filter = MOUSE_FILTER_IGNORE
		node.focus_mode = FOCUS_NONE
	for child in node.get_children(): _ignore_input(child)

func _fit() -> void:
	if surface.size.x < 1 or surface.size.y < 1: return
	pointer = -1
	var viewport_size := get_viewport_rect().size
	var safe := preload("res://scripts/ui/ui_layout.gd").safe_insets(viewport_size)
	canvas.size = viewport_size - Vector2(safe.x+safe.z,safe.y+safe.w)
	var ratio := surface.size / canvas.size
	canvas.scale = Vector2.ONE * minf(ratio.x,ratio.y)
	canvas.position = (surface.size - canvas.size*canvas.scale)/2
	layout.apply()
	_select(selected)
	canvas.queue_redraw()

func _fixed_area(key: String) -> Rect2:
	var item: Array = reserved[key]
	return Rect2(canvas.size * item[0] + item[1],item[2])

func _background() -> void:
	var area := Rect2(Vector2.ZERO,canvas.size)
	canvas.draw_rect(area,Color("0c2c39"))
	for x in range(0,int(canvas.size.x),50):
		canvas.draw_line(Vector2(x,0),Vector2(x,canvas.size.y),Color("153845"))
	for y in range(0,int(canvas.size.y),50):
		canvas.draw_line(Vector2(0,y),Vector2(canvas.size.x,y),Color("153845"))
	canvas.draw_rect(area,Color("4a818f"),false,2)
	var middle := canvas.size/2
	canvas.draw_dashed_line(Vector2(middle.x,0),Vector2(middle.x,canvas.size.y),Color("336573"),2,12)
	for key in reserved:
		var rect := _fixed_area(key)
		canvas.draw_rect(rect,Color("213f4c"))
		canvas.draw_rect(rect,Color("598494"),false,1.5)
		var title := tr("小地图") if key == "Radar" else tr("耐久")
		if key == "WeaponBar/Secondary": title = tr("副射")
		if key == "WeaponBar/Primary": title = tr("主射")
		canvas.draw_string(get_theme_default_font(),rect.position+Vector2(0,rect.size.y/2+6),title,HORIZONTAL_ALIGNMENT_CENTER,rect.size.x,17,Color("a2c6d0"))

func _outline() -> void:
	var bounds: Rect2 = layout.bounds[selected]
	outline.draw_rect(bounds.grow(4),Color("50edff1a"))
	outline.draw_rect(bounds.grow(4),Color("50edff"),false,2.5)

func _select(key: String) -> void:
	selected = key
	picker.select(Layout.LABELS.keys().find(key))
	var spec: Dictionary = layout.options.get(key,{})
	scale_slider.set_value_no_signal(spec.get("scale",1.0)*100)
	opacity_slider.set_value_no_signal(spec.get("alpha",1.0)*100)
	_update_labels()

func _update_labels() -> void:
	size_value.text = "%d%%" % scale_slider.value
	alpha_value.text = "%d%%" % opacity_slider.value
	notice.text = "拖动调整位置，摇杆仍可浮动"
	var box: Rect2 = layout.bounds[selected]
	for key in reserved:
		if box.intersects(_fixed_area(key)): notice.text = "与固定界面重叠"
	outline.queue_redraw()

func _change(prop: String, value: float) -> void:
	var spec: Dictionary = layout.options.get_or_add(selected,{})
	spec[prop] = value
	layout.place(selected)
	_update_labels()

func _drag(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT: return
	var touch := event is InputEventScreenTouch or event is InputEventScreenDrag
	if not touch and not (event is InputEventMouseButton or event is InputEventMouseMotion): return
	if not touch and event.device == InputEvent.DEVICE_ID_EMULATION: return
	var id: int = event.index if touch else -2
	var point: Vector2 = (event.position - canvas.position) / canvas.scale
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		if not event.pressed or event.canceled:
			if pointer == id: pointer = -1
			return
		if pointer != -1: return
		var hit := ""
		var best := INF
		for key in layout.bounds:
			var box: Rect2 = layout.bounds[key]
			if not box.has_point(point): continue
			var distance := point.distance_squared_to(box.get_center())
			if key == selected or distance < best:
				hit = key
				best = distance
				if key == selected: break
		if hit.is_empty(): return
		pointer = id
		_select(hit)
		grab_offset = layout.bounds[hit].get_center() - point
		last_position = point
	elif pointer == id and point.distance_to(last_position) > 0.5:
		last_position = point
		var half: Vector2 = layout.bounds[selected].size/2
		var center := (point + grab_offset).clamp(half,canvas.size-half) / canvas.size
		var spec: Dictionary = layout.options.get_or_add(selected,{})
		spec.x = center.x
		spec.y = center.y
		layout.place(selected)
		_update_labels()

func _save() -> void:
	Session.set_setting("touchLayout",layout.options.duplicate(true))
	queue_free()
