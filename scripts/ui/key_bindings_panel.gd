extends VBoxContainer

const Keyboard = preload("res://scripts/core/battle_bindings.gd")
const Pad = preload("res://scripts/core/gamepad_bindings.gd")
var bindings: Script
var setting: String
var gamepad: bool
var keys: Dictionary
var buttons := {}
var pending := ""
var hint := Label.new()
var reset := Button.new()

func _init(for_pad := false) -> void:
	gamepad = for_pad
	bindings = Pad if gamepad else Keyboard
	setting = "gamepadBindings" if gamepad else "keyBindings"

func _ready() -> void:
	keys = bindings.load_keys(Session.settings[setting])
	var header := HBoxContainer.new()
	add_child(header)
	hint.size_flags_horizontal = SIZE_EXPAND_FILL
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hint.modulate = Color("96e7fa")
	header.add_child(hint)
	reset.text = "恢复默认按键"
	reset.custom_minimum_size = Vector2(156,44)
	reset.pressed.connect(_reset)
	header.add_child(reset)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.get_v_scroll_bar().custom_minimum_size.x = 14
	add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation",16)
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = SIZE_EXPAND_FILL
	inset.add_theme_constant_override("margin_right",20)
	scroll.add_child(inset)
	inset.add_child(grid)
	for action in keys:
		var row := HBoxContainer.new()
		row.size_flags_horizontal = SIZE_EXPAND_FILL
		grid.add_child(row)
		var title := Label.new()
		title.text = bindings.TITLES[action]
		title.size_flags_horizontal = SIZE_EXPAND_FILL
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(title)
		var button := Button.new()
		button.name = action
		button.clip_text = true
		button.custom_minimum_size = Vector2(150,43)
		button.pressed.connect(_listen.bind(action))
		row.add_child(button)
		buttons[action] = button
	visibility_changed.connect(cancel_capture)
	_refresh()

func _reset() -> void:
	keys = bindings.DEFAULTS.duplicate()
	_save()

func _refresh() -> void:
	for action in keys:
		var button: Button = buttons[action]
		button.text = bindings.caption(keys[action])
		button.tooltip_text = tr(bindings.TITLES[action]) + "  ·  " + button.text
		button.modulate = Color.WHITE if keys[action] == bindings.DEFAULTS[action] else Color("73edff")
	hint.text = "点击按键后输入新键，重复按键会互换"

func _listen(action: String) -> void:
	pending = action
	buttons[action].text = "等待输入"
	buttons[action].modulate = Color("ffce72")
	hint.text = "按下手柄按键或扳机，Menu / Esc 取消" if gamepad else "按下键盘或鼠标按键，Esc 取消"

func cancel_capture() -> void:
	if pending.is_empty(): return
	pending = ""
	_refresh()

func _save() -> void:
	pending = ""
	Session.set_setting(setting,keys.duplicate())
	_refresh()

func _input(event: InputEvent) -> void:
	if pending.is_empty() or not is_visible_in_tree(): return
	var code: int = bindings.event_code(event)
	if gamepad:
		if event is InputEventJoypadMotion:
			if code == 0 or event.axis_value < 0.5: return
		elif not event.is_pressed(): return
		get_viewport().set_input_as_handled()
		if code == JOY_BUTTON_START + 1 or not (event is InputEventJoypadButton or event is InputEventJoypadMotion):
			cancel_capture()
			return
	else:
		if not (event is InputEventKey or event is InputEventMouseButton or event is InputEventScreenTouch): return
		get_viewport().set_input_as_handled()
		if not event.is_pressed(): return
		if event is InputEventScreenTouch:
			cancel_capture()
			return
	if code == 0: return
	if code == KEY_ESCAPE or code == keys[pending]:
		cancel_capture()
		return
	var conflict = keys.find_key(code)
	if not bindings.accepts(pending,code) or (conflict != null and not bindings.accepts(conflict,keys[pending])):
		hint.text = "此键为保留键或不支持长按，请换一个键"
		return
	if conflict != null: keys[conflict] = keys[pending]
	keys[pending] = code
	_save()
	if conflict != null: hint.text = tr("已交换按键") + " · " + tr(bindings.TITLES[conflict])

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT: cancel_capture()
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and pending.is_empty(): _refresh()
