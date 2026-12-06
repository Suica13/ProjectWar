extends SceneTree
var failures := 0
func _initialize() -> void:
	call_deferred("run")
func _check(ok: bool, message: String) -> void:
	print("PASS: " if ok else "FAIL: ", message)
	if not ok: failures += 1
func _send_touch(index: int, point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = point
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
func _send_drag(index: int, point: Vector2, relative: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = point
	event.relative = relative
	Input.parse_input_event(event)
	Input.flush_buffered_events()
func run() -> void:
	root.size = Vector2i(1280, 720)
	var page: Control = load("res://scenes/main_menu/pages/base/formation.tscn").instantiate()
	root.add_child(page)
	page.size = Vector2(1200, 650)
	for frame in range(20): await process_frame
	var browser: Control = page.get_node("Body/UnitBrowser")
	var scroll: ScrollContainer = browser.get_node("Scroll")
	var rows: Control = scroll.get_node("Rows")
	_check(rows.get_child_count() >= 10, "formation unit list populated")
	var first_row: Control = rows.get_child(0)
	var icon: Control = first_row.get_node("Row/Icon")
	_check(icon.mouse_filter == Control.MOUSE_FILTER_STOP, "portrait keeps drag source")
	_check(first_row.mouse_filter == Control.MOUSE_FILTER_IGNORE, "card background passes touch to list")
	_check(first_row.get_node("Row/Info").mouse_filter == Control.MOUSE_FILTER_IGNORE, "card labels pass touch to list")
	var start: Vector2 = first_row.get_node("Row/Info").get_global_rect().get_center()
	print("TOUCH ", start, " SCROLL ", scroll.get_global_rect(), " HEIGHT ", rows.size.y)
	_send_touch(7, start, true)
	var point: Vector2 = start
	for i in range(12):
		var next: Vector2 = point + Vector2(0, -16)
		_send_drag(7, next, next - point)
		point = next
		await process_frame
	_send_touch(7, point, false)
	for frame in range(10): await process_frame
	print("SCROLL_VERTICAL ", scroll.scroll_vertical)
	_check(scroll.scroll_vertical > 30, "finger swipe on unit information scrolls list")
	scroll.scroll_vertical = 0
	await process_frame
	var action_button: Button = first_row.get_node("Row/Actions/Customize")
	var pressed_count := [0]
	action_button.pressed.connect(func(): pressed_count[0] += 1)
	var button_point: Vector2 = action_button.get_global_rect().get_center()
	_send_touch(8, button_point, true)
	point = button_point
	for i in range(12):
		var next: Vector2 = point + Vector2(0, -16)
		_send_drag(8, next, next - point)
		point = next
		await process_frame
	_send_touch(8, point, false)
	_check(scroll.scroll_vertical > 30, "finger swipe starting on action area scrolls list")
	_check(pressed_count[0] == 0, "swiping an action area does not press its button")
	scroll.scroll_vertical = 0
	await process_frame
	button_point = action_button.get_global_rect().get_center()
	_send_touch(10, button_point, true)
	_send_touch(10, button_point, false)
	await process_frame
	_check(pressed_count[0] == 1, "tapping an action button still works")
	scroll.scroll_vertical = 0
	await process_frame
	var icon_point: Vector2 = icon.get_global_rect().get_center()
	_send_touch(9, icon_point, true)
	_send_drag(9, icon_point + Vector2(0, -100), Vector2(0, -100))
	_send_touch(9, icon_point + Vector2(0, -100), false)
	_check(scroll.scroll_vertical == 0, "portrait drag does not scroll list")
	_check(icon.has_method("_get_drag_data"), "portrait still supports drag to formation slot")
	page.queue_free()
	await process_frame
	print("FORMATION TOUCH failures=", failures)
	quit(failures)
