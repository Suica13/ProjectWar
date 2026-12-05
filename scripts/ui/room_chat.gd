extends VBoxContainer
func _ready():
 $Compose/Send.pressed.connect(send)
 $Compose/Input.text_submitted.connect(func(_text): send())
 Session.room_chat_changed.connect(refresh); refresh()
func send():
 Session.post_room_message($Compose/Input.text); $Compose/Input.clear()
func refresh(): $History.text = "\n".join(Session.room_messages)
