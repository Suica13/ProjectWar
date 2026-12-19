extends PanelContainer
var chat: VBoxContainer
var toggle: Button
var preview := Label.new()
var timer := Timer.new()
func _ready() -> void:
 chat=$Chat
 toggle=get_parent().get_node("ChatToggle")
 toggle.pressed.connect(open)
 chat.sent.connect(close)
 preview.auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED
 toggle.add_child(preview)
 preview.position=Vector2(0,toggle.size.y+4)
 preview.size=Vector2(330,54)
 preview.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
 preview.max_lines_visible=2
 preview.mouse_filter=Control.MOUSE_FILTER_IGNORE
 preview.add_theme_font_size_override("font_size",16)
 preview.add_theme_constant_override("outline_size",5)
 preview.add_theme_color_override("font_outline_color",Color("071924"))
 add_child(timer);timer.one_shot=true;timer.timeout.connect(preview.hide)
 chat.message_received.connect(func(text):
  preview.text=text;preview.show();timer.start(5.0))
 hide()
func open() -> void:
 show()
 var input: LineEdit = chat.get_node("Compose/Input")
 input.grab_focus()
 input.edit()
func close() -> void:
 chat.get_node("Compose/Input").release_focus();hide()
