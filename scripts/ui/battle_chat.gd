extends PanelContainer
var chat: VBoxContainer
var toggle: Button
func _ready() -> void:
 chat=$Chat
 toggle=get_parent().get_node("ChatToggle")
 toggle.pressed.connect(open)
 chat.get_node("Compose/Input").text_submitted.connect(func(_text):close())
 chat.get_node("Compose/Send").pressed.connect(close)
 hide()
func open() -> void:
 show();chat.get_node("Compose/Input").grab_focus()
func close() -> void:
 chat.get_node("Compose/Input").release_focus();hide()
