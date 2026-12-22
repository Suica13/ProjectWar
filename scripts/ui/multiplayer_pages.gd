extends Control
signal navigate(page:String)
const W=preload("res://scripts/ui/menu_widgets.gd")
@export var page:="create_battle"
var selected_address:=""
var row_signature:=""
func _ready() -> void:
 LobbyClient.changed.connect(refresh)
 LobbyClient.room_changed.connect(room_update)
 LobbyClient.server_status_changed.connect(refresh_status)
 match page:
  "create_battle":
   $Choices/Offline.pressed.connect(func():LobbyClient.disconnect_server();Session.create_room();navigate.emit("room"))
   $Choices/Multiplayer.pressed.connect(func():navigate.emit("server_browser"))
   $Choices/Back.pressed.connect(func():navigate.emit("lobby"))
  "server_browser":
   $Servers/Primary.pressed.connect(func():select_server(0))
   $Servers/Test.pressed.connect(func():select_server(1))
   $Servers/Refresh.pressed.connect(LobbyClient.refresh_servers)
   $Custom/Address.text=LobbyClient.endpoint
   $Custom/Address.text_submitted.connect(func(_text):connect_selected())
   $Actions/Connect.pressed.connect(connect_selected)
   $Actions/Back.pressed.connect(func():LobbyClient.disconnect_server();navigate.emit("create_battle"))
   $Actions/Main.pressed.connect(func():LobbyClient.disconnect_server();navigate.emit("lobby"))
   LobbyClient.refresh_servers()
  "room_browser":
   $Table/Column/Header.resized.connect(align_table)
   for heading in $Table/Column/Header.get_children():heading.add_theme_color_override("font_color",Color("88d9f2"));heading.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
   $Heading/Refresh.pressed.connect(LobbyClient.refresh_rooms)
   $Actions/Disconnect.pressed.connect(func():LobbyClient.disconnect_server();navigate.emit("server_browser"))
   $Actions/Create.pressed.connect(create_dialog)
   LobbyClient.refresh_rooms()
 refresh();refresh_status();room_update()
func select_server(index:int) -> void:
 selected_address=str(LobbyClient.servers[index].address)
 $Custom/Address.text=selected_address
 if LobbyClient.servers[index].state=="在线" and LobbyClient.state!="connecting":connect_selected()
func connect_selected() -> void:
 LobbyClient.connect_server($Custom/Address.text,Session.pilot_name)
func refresh_status() -> void:
 if page!="server_browser":return
 for pair in [[0,"Servers/Primary"],[1,"Servers/Test"]]:
  var item:Dictionary=LobbyClient.servers[pair[0]]
  var suffix:="　玩家 %d　延迟 %d ms" % [item.players,item.latency] if item.state=="在线" else ""
  var button:Button=get_node(pair[1]);button.text=str(item.name)+"　"+str(item.state)+suffix;button.disabled=str(item.address).is_empty()
func refresh() -> void:
 if page=="server_browser":
  $Status.text="正在连接…" if LobbyClient.state=="connecting" else LobbyClient.last_error
  $Actions/Connect.disabled=LobbyClient.state=="connecting"
  if LobbyClient.state=="connected":navigate.emit("multiplayer_room" if not LobbyClient.room.is_empty() else "room_browser")
 elif page=="room_browser":
  if LobbyClient.state!="connected":navigate.emit("server_browser");return
  $Server.text=LobbyClient.server_name+"　"+LobbyClient.endpoint
  $Population.text="在线玩家 %d　延迟 %s" % [LobbyClient.players,(str(LobbyClient.latency_ms)+" ms") if LobbyClient.latency_ms>=0 else "检测中"]
  $Status.text=LobbyClient.last_error
  var signature:=JSON.stringify(LobbyClient.rooms)
  if signature==row_signature:return
  row_signature=signature;var rows=$Table/Column/Scroll/Rows;W.clear(rows)
  if LobbyClient.rooms.is_empty():rows.add_child(W.label("暂无房间",20))
  for room in LobbyClient.rooms:
   var row=preload("res://scenes/main_menu/components/room_row.tscn").instantiate()
   rows.add_child(row)
   row.get_node("Name").text=str(room.name)
   row.get_node("Name").tooltip_text=str(room.name)
   row.get_node("State").text="等待中" if room.state=="waiting" else "作战中"
   row.get_node("State").modulate=Color("77edd8") if room.state=="waiting" else Color("ffca72")
   row.get_node("Players").text="%d / %d" % [room.players,room.capacity]
   var join:Button=row.get_node("Join")
   join.pressed.connect(LobbyClient.join_room.bind(int(room.id)))
   join.disabled=int(room.players)>=int(room.capacity) or room.state!="waiting"
  call_deferred("align_table")
func room_update() -> void:
 if page=="room_browser" and not LobbyClient.room.is_empty():navigate.emit("multiplayer_room")
func create_dialog() -> void:
 var dialog=preload("res://scenes/main_menu/components/create_room_dialog.tscn").instantiate()
 var title:LineEdit=dialog.get_node("Form/RoomName")
 title.text=tr("%s的房间") % Session.pilot_name
 var map_select:OptionButton=dialog.get_node("Form/Map")
 var cancel:Button=dialog.get_node("Form/Actions/Cancel")
 var confirm:Button=dialog.get_node("Form/Actions/Confirm")
 for map in Session.map_catalog:
  var seats:=preload("res://scripts/core/map_rules.gd").team_capacity(map.id)
  map_select.add_item("%s · %d vs %d" % [map.name,seats,seats])
 title.text_changed.connect(func(value):confirm.disabled=value.strip_edges().is_empty())
 confirm.pressed.connect(func():
  if title.text.strip_edges().is_empty():return
  LobbyClient.create_room(title.text.strip_edges(),preload("res://scripts/core/map_rules.gd").team_capacity(Session.map_catalog[map_select.selected].id)*2,"host",Session.map_catalog[map_select.selected].id)
  dialog.queue_free())
 cancel.pressed.connect(dialog.queue_free);dialog.close_requested.connect(dialog.queue_free)
 add_child(dialog);dialog.popup_centered(Vector2i(640,390));title.grab_focus()

func align_table() -> void:
 if page!="room_browser":return
 var header=$Table/Column/Header
 var width:float=maxf(0,header.size.x-24)
 var weights=[0.34,0.29,0.21,0.16]
 var groups:Array=[header]
 for row in $Table/Column/Scroll/Rows.get_children():
  if row is HBoxContainer:groups.append(row)
 for group in groups:
  for i in range(group.get_child_count()):
   var cell:Control=group.get_child(i)
   cell.size_flags_horizontal=Control.SIZE_FILL
   cell.custom_minimum_size.x=floor(width*weights[i])
