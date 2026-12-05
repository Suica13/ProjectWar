extends PanelContainer
var chat: VBoxContainer
var toggle: Button
func _ready() -> void:
 name="BattleChat"
 position=Vector2(20,320);size=Vector2(340,190)
 add_theme_stylebox_override("panel",preload("res://scripts/ui/menu_widgets.gd").style("102733dd","426779"))
 chat=preload("res://scenes/shared/room_chat.tscn").instantiate();add_child(chat)
 toggle=Button.new();toggle.text="聊天 [Enter]";toggle.position=Vector2(20,280);toggle.size=Vector2(110,32)
 get_parent().add_child(toggle);toggle.pressed.connect(open)
 chat.get_node("Compose/Input").text_submitted.connect(func(_text):close())
 chat.get_node("Compose/Send").pressed.connect(close)
 hide()
func open() -> void:
 show();chat.get_node("Compose/Input").grab_focus()
func close() -> void:
 chat.get_node("Compose/Input").release_focus();hide()
