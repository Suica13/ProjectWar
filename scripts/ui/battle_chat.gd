extends PanelContainer
# One history stays in the HUD. Only composing takes focus away from gameplay.
var chat: VBoxContainer
var toggle: Button
var editing := false
var available := false
var touch := false
var passive_style := StyleBoxEmpty.new()
var history_style := StyleBoxEmpty.new()
@onready var history: RichTextLabel = $Chat/History
@onready var entry: LineEdit = $Chat/Compose/Input

func _ready() -> void:
	chat = $Chat
	toggle = get_parent().get_node("ChatToggle")
	toggle.pressed.connect(func():
		if editing: close()
		else: open())
	chat.sent.connect(close)
	chat.message_received.connect(_on_message)
	$Chat/Title.hide()
	history.add_theme_stylebox_override("normal",history_style)
	history.resized.connect(_fit_lines)
	history.add_theme_font_size_override("normal_font_size",16)
	history.add_theme_constant_override("outline_size",4)
	history.add_theme_color_override("font_outline_color",Color("061924"))
	history.add_theme_constant_override("line_separation",3)
	history.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	close()

func set_context(enabled: bool, mobile: bool) -> void:
	if available == enabled and touch == mobile: return
	available = enabled
	touch = mobile
	if not available and editing: close()
	else: _refresh()

func _on_message(_text: String) -> void:
	visible = available and (editing or not history.text.is_empty())
	if not editing: _latest.call_deferred()

# Reserve the fractional row below the history so the oldest visible line
# isn't sliced through the middle when the log follows its last message.
func _fit_lines() -> void:
	if history.get_line_count() < 2: return
	var row_height := roundi(history.get_line_offset(1) - history.get_line_offset(0))
	if row_height <= 0: return
	var spare := int(history.size.y) % row_height
	if history_style.content_margin_bottom != spare:
		history_style.content_margin_bottom = spare

func _latest() -> void:
	if is_visible_in_tree():
		_fit_lines()
		history.get_v_scroll_bar().value = history.get_v_scroll_bar().max_value

func _refresh() -> void:
	toggle.visible = touch and available
	visible = available and (editing or not history.text.is_empty())
	# Leave the mobile thumb area clear while playing. The open panel can
	# occupy the rest of the left column because movement is then suspended.
	offset_top = 330.0 if touch else 388.0
	offset_bottom = -292.0 if touch and not editing else -66.0
	$Chat/Compose.visible = editing
	if editing: remove_theme_stylebox_override("panel")
	else: add_theme_stylebox_override("panel",passive_style)
	mouse_filter = Control.MOUSE_FILTER_STOP if editing else Control.MOUSE_FILTER_IGNORE
	chat.mouse_filter = mouse_filter
	history.mouse_filter = mouse_filter
	history.get_v_scroll_bar().mouse_filter = mouse_filter
	history.get_v_scroll_bar().modulate.a = 1.0 if editing else 0.0
	_latest.call_deferred()

func open() -> void:
	editing = true
	available = true
	_refresh()
	entry.grab_focus()
	entry.edit()

func close() -> void:
	editing = false
	entry.release_focus()
	_refresh()
