extends VBoxContainer
signal sent
signal message_received(text: String)
var online_mode := false
func _ready():
 $History.auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED
 online_mode=not LobbyClient.battle.is_empty()
 var ancestor = get_parent()
 while ancestor != null:
  if ancestor.get_script() == load("res://scripts/ui/offline_room.gd"):
   online_mode = ancestor.online_mode; break
  ancestor = ancestor.get_parent()
 $Compose/Input.max_length=300 if online_mode else 500
 $Compose/Send.pressed.connect(send)
 $Compose/Input.text_submitted.connect(func(_text): send())
 if online_mode: LobbyClient.room_changed.connect(refresh)
 else: Session.room_chat_changed.connect(refresh)
 refresh()
func send():
 var message: String = $Compose/Input.text.strip_edges()
 if message.is_empty(): return
 if online_mode:
  if LobbyClient.state!="connected" or LobbyClient.room.is_empty():
   $History.text += "\n" + tr("连接中断，消息未发送")
   return
  LobbyClient.chat(message)
 else: Session.post_room_message(message)
 $Compose/Input.clear()
 sent.emit()
func _message(sender: String, message: String) -> String:
 if sender == "系统": return tr("系统") + ": " + tr(message)
 return sender + ": " + message
func _notification(what):
 if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready(): refresh()
func refresh():
 var previous: String = $History.text
 if online_mode:
  $History.text = "\n".join(LobbyClient.room.get("messages",[]).map(func(m):return _message(str(m.name), str(m.text))))
 else: $History.text = "\n".join(Session.room_messages.map(func(line):return _message("系统",line.substr(4)) if line.begins_with("系统: ") else line))
 if previous != $History.text and not $History.text.is_empty():
  message_received.emit($History.text.get_slice("\n",$History.text.count("\n")))
