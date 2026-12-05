extends VBoxContainer
var online_mode := false
func _ready():
 online_mode=not LobbyClient.battle.is_empty()
 var ancestor = get_parent()
 while ancestor != null:
  if ancestor.get_script() == load("res://scripts/ui/offline_room.gd"):
   online_mode = ancestor.online_mode; break
  ancestor = ancestor.get_parent()
 $Compose/Send.pressed.connect(send)
 $Compose/Input.text_submitted.connect(func(_text): send())
 if online_mode: LobbyClient.room_changed.connect(refresh)
 else: Session.room_chat_changed.connect(refresh)
 refresh()
func send():
 if online_mode: LobbyClient.chat($Compose/Input.text)
 else: Session.post_room_message($Compose/Input.text)
 $Compose/Input.clear()
func refresh():
 if online_mode:
  $History.text = "\n".join(LobbyClient.room.get("messages",[]).map(func(m):return str(m.name)+": "+str(m.text)))
 else: $History.text = "\n".join(Session.room_messages)
