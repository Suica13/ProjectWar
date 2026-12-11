extends Node
var scroll: ScrollContainer
var active := false
var moved := false
var start := Vector2.ZERO
var previous := Vector2.ZERO
var finger := -1
static func install(target: ScrollContainer):
	var helper = load("res://scripts/ui/drag_scroll.gd").new(); helper.scroll = target; target.add_child(helper)
	var bar := target.get_v_scroll_bar()
	bar.custom_minimum_size.x = 14
	for key in ["grabber", "grabber_highlight", "grabber_pressed"]:
		var style := StyleBoxFlat.new(); style.bg_color = Color("709aaa"); style.content_margin_left = 7; style.content_margin_right = 7; style.set_corner_radius_all(3); bar.add_theme_stylebox_override(key,style)
func _input(event: InputEvent):
	if not scroll.is_visible_in_tree(): active = false; return
	var press: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT or event is InputEventScreenTouch
	if press:
		if event.pressed:
			if not scroll.get_global_rect().has_point(event.position) or scroll.get_v_scroll_bar().get_global_rect().has_point(event.position): return
			active = true; moved = false; start = event.position; previous = start; finger = event.index if event is InputEventScreenTouch else -1
		elif active:
			active = false
			if moved: get_viewport().set_input_as_handled()
	elif active and (event is InputEventMouseMotion and finger == -1 or event is InputEventScreenDrag and event.index == finger):
		if not moved and start.distance_to(event.position) < 8: return
		moved = true
		var inverse := scroll.get_global_transform_with_canvas().affine_inverse()
		scroll.scroll_vertical -= roundi((inverse * event.position).y - (inverse * previous).y)
		previous = event.position; get_viewport().set_input_as_handled()
