extends VBoxContainer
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
   $Table.add_theme_stylebox_override("panel",W.style("182630","3c6576"))
   $Table/Column/Header.resized.connect(align_table)
   for heading in $Table/Column/Header.get_children():heading.add_theme_color_override("font_color",Color("88d9f2"));heading.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
   for action in [$Actions/Create,$Heading/Refresh]:action.add_theme_stylebox_override("normal",W.style("005069","39bad6"))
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
   var row:=HBoxContainer.new();row.custom_minimum_size.y=52;rows.add_child(row)
   for value in [room.name,"等待中" if room.state=="waiting" else "作战中","%d / %d" % [room.players,room.capacity]]:
    var text=W.label(str(value),18);text.size_flags_stretch_ratio=1
    if row.get_child_count()==0:text.auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED
    row.add_child(text)
   var join=W.button("加入房间",func():LobbyClient.join_room(int(room.id)));join.custom_minimum_size.x=150;join.disabled=int(room.players)>=int(room.capacity) or room.state!="waiting";row.add_child(join)
  call_deferred("align_table")
func room_update() -> void:
 if page=="room_browser" and not LobbyClient.room.is_empty():navigate.emit("multiplayer_room")
func create_dialog() -> void:
 var dialog:=Window.new()
 dialog.name="CreateRoomDialog";dialog.title="创建多人房间"
 dialog.transient=true;dialog.exclusive=true;dialog.unresizable=true
 var backdrop:=Panel.new();backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);backdrop.add_theme_stylebox_override("panel",W.style("102733","39bad6"));dialog.add_child(backdrop)
 dialog.min_size=Vector2i(580,480)
 var column:=VBoxContainer.new();column.name="Form"
 column.add_theme_constant_override("separation",12)
 dialog.add_child(column);column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 column.offset_left=16;column.offset_top=16;column.offset_right=-16;column.offset_bottom=-16
 column.add_child(W.label("创建多人房间",26))
 column.add_child(W.label("设置房间后点击确认创建，再邀请玩家或添加 AI。",15))
 column.add_child(W.label("房间名称",18))
 var title:=LineEdit.new();title.name="RoomName";title.max_length=48
 title.text=tr("%s的房间") % Session.pilot_name;title.placeholder_text="请输入房间名称"
 title.custom_minimum_size.y=42;column.add_child(title)
 var options:=HBoxContainer.new();options.add_theme_constant_override("separation",16);column.add_child(options)
 var counts:=VBoxContainer.new();counts.size_flags_horizontal=Control.SIZE_EXPAND_FILL;options.add_child(counts)
 counts.add_child(W.label("地图 / 玩家与 AI 席位",18))
 var map_select:=OptionButton.new();map_select.name="Map";map_select.custom_minimum_size.y=42;counts.add_child(map_select)
 for map in Session.map_catalog:
  var seats:=preload("res://scripts/core/map_rules.gd").team_capacity(map.id)
  map_select.add_item("%s · %d vs %d" % [map.name,seats,seats])
 column.add_child(W.label("战斗与 AI 管理方式",18))
 var authority:=OptionButton.new();authority.name="Authority";authority.custom_minimum_size.y=42
 authority.add_item("房主权威（默认）");authority.add_item("服务端权威");column.add_child(authority)
 var hint=W.label("房主运行战斗与 AI，减轻服务端负担；房主离开会结束当前战斗。",15);column.add_child(hint)
 authority.item_selected.connect(func(index):hint.text="房主运行战斗与 AI，减轻服务端负担；房主离开会结束当前战斗。" if index==0 else "服务端启动独立战斗进程，负责战斗判定与 AI，消耗服务端计算资源。")
 var spacer:=Control.new();spacer.size_flags_vertical=Control.SIZE_EXPAND_FILL;column.add_child(spacer)
 var actions:=HBoxContainer.new();actions.alignment=BoxContainer.ALIGNMENT_END;actions.add_theme_constant_override("separation",12);column.add_child(actions)
 var cancel:=Button.new();cancel.name="Cancel";cancel.text="取消";actions.add_child(cancel)
 var confirm:=Button.new();confirm.name="Confirm";confirm.text="确认创建";actions.add_child(confirm)
 for button in [confirm,cancel]:button.custom_minimum_size=Vector2(150,46)
 confirm.add_theme_stylebox_override("normal",W.style("005069","39bad6"))
 title.text_changed.connect(func(value):confirm.disabled=value.strip_edges().is_empty())
 confirm.pressed.connect(func():
  if title.text.strip_edges().is_empty():return
  LobbyClient.create_room(title.text.strip_edges(),preload("res://scripts/core/map_rules.gd").team_capacity(Session.map_catalog[map_select.selected].id)*2,"host" if authority.selected==0 else "server",Session.map_catalog[map_select.selected].id)
  dialog.queue_free())
 cancel.pressed.connect(dialog.queue_free);dialog.close_requested.connect(dialog.queue_free)
 add_child(dialog);dialog.popup_centered(Vector2i(640,540));title.grab_focus()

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
