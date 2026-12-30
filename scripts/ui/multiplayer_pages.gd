extends Control
signal navigate(page:String)
signal formation_requested
const W=preload("res://scripts/ui/menu_widgets.gd")
const Modes=preload("res://scripts/core/battle_modes.gd")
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
   $Heading/Available.toggled.connect(func(_value):refresh())
   $Actions/Formation.pressed.connect(func():formation_requested.emit())
   _show_formation()
   poll_after=Time.get_ticks_msec()+2500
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
  var suffix:="　"+tr("玩家 %d　延迟 %d ms") % [item.players,item.latency] if item.state=="在线" else ""
  var button:Button=get_node(pair[1]);button.text=str(item.name)+"　"+tr(str(item.state))+suffix;button.disabled=str(item.address).is_empty()
func refresh() -> void:
 if page=="server_browser":
  $Status.text="正在连接…" if LobbyClient.state=="connecting" else LobbyClient.last_error
  $Actions/Connect.disabled=LobbyClient.state=="connecting"
  if LobbyClient.state=="connected":navigate.emit("multiplayer_room" if not LobbyClient.room.is_empty() else "room_browser")
 elif page=="room_browser":
  if LobbyClient.state!="connected":navigate.emit("server_browser");return
  _refresh_rooms()
func room_update() -> void:
 if page=="room_browser" and not LobbyClient.room.is_empty() and LobbyClient.battle.is_empty():call_deferred("_enter_room")
func _enter_room():
 if is_inside_tree() and LobbyClient.battle.is_empty() and not LobbyClient.room.is_empty():navigate.emit("multiplayer_room")
func create_dialog() -> void:
 var dialog=preload("res://scenes/main_menu/components/create_room_dialog.tscn").instantiate()
 var title:LineEdit=dialog.get_node("Form/RoomName")
 title.text=tr("%s的房间") % Session.pilot_name
 var map_select:OptionButton=dialog.get_node("Form/Map")
 var cancel:Button=dialog.get_node("Form/Actions/Cancel")
 var confirm:Button=dialog.get_node("Form/Actions/Confirm")
 var picker=dialog.get_node("Form/Modes")
 var matchup:OptionButton=dialog.get_node("Form/Skirmish/Matchup")
 for key in Modes.MATCHUPS:matchup.add_item(Modes.LABELS[key])
 var attacker:OptionButton=dialog.get_node("Form/Skirmish/Attacker")
 for label in ["A 队进攻","B 队进攻"]:attacker.add_item(label)
 for map in Session.map_catalog:
  var seats:=preload("res://scripts/core/map_rules.gd").team_capacity(map.id)
  map_select.add_item("%s · %d vs %d" % [preload("res://scripts/core/map_rules.gd").map_label(map),seats,seats])
 var test_map:=Label.new()
 test_map.text=tr(Modes.ADVANCE_TITLE)+" · 18 vs 18"
 dialog.get_node("Form").add_child(test_map)
 dialog.get_node("Form").move_child(test_map,map_select.get_index())
 var update_confirm:=func():
  test_map.visible=picker.selected_path[2]=="breakthrough"
  dialog.get_node("Form/Skirmish").visible=picker.selected_path[0]=="skirmish" and LobbyClient.supports_breakthrough
  attacker.visible=test_map.visible
  map_select.visible=not test_map.visible
  confirm.disabled=not picker.available() or title.text.strip_edges().is_empty()
  confirm.text="确认创建" if picker.available() else "暂未开放"
 title.text_changed.connect(func(_value):update_confirm.call())
 picker.selection_changed.connect(update_confirm)
 confirm.pressed.connect(func():
  if not picker.available() or title.text.strip_edges().is_empty():return
  var map_id:String=Modes.ADVANCE_MAP if test_map.visible else Session.map_catalog[map_select.selected].id
  var capacity:=preload("res://scripts/core/map_rules.gd").team_capacity(map_id)*2
  LobbyClient.create_room(title.text.strip_edges(),capacity,"host",map_id,picker.selected_path[2],Modes.MATCHUPS[matchup.selected],attacker.selected)
  dialog.queue_free())
 cancel.pressed.connect(dialog.queue_free);dialog.close_requested.connect(dialog.queue_free)
 add_child(dialog)
 picker.project({},true,LobbyClient.supports_breakthrough)
 update_confirm.call()
 dialog.popup_centered();title.grab_focus()

var room_nodes := {}
var current_rooms := {}
var poll_after := 0
var pending_join := -1
var join_timeout := 0
const SKY := {"rain":"雨天","fog":"雾天","clear":"晴天","snow":"雪天"}
const CLOCK := {"night":"夜晚","dusk":"黄昏","day":"白天","dawn":"黎明"}

func _process(_delta:float) -> void:
 if page!="room_browser" or LobbyClient.state!="connected" or not LobbyClient.room.is_empty() or not LobbyClient.battle.is_empty():return
 var now:=Time.get_ticks_msec()
 if pending_join>=0 and now>join_timeout:
  pending_join=-1
  row_signature=""
  refresh()
 if now>=poll_after:
  poll_after=now+2500
  LobbyClient.send({"type":"list"})

func _show_formation():
 var total:=0
 for config in Session.formation:
  var icon:=TextureRect.new()
  icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
  icon.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
  icon.custom_minimum_size=Vector2(44,44)
  if config.get("enabled",false):
   var info:Dictionary=Catalog.index.get(config.unit,{})
   total+=Session.loadout_cost(config)
   if not str(info.get("icon","")).is_empty():
    icon.texture=preload("res://scripts/rendering/unit_texture_atlas.gd").texture(info.icon)
    icon.tooltip_text=tr(info.name)
  $Actions/Squad.add_child(icon)
 $Actions/Cost.text="COST  %d"%total

var team_picker:Window
var picker_room:=-1
var picker_match:=-1
const Factions=preload("res://scripts/core/faction_rules.gd")

func _join(id:int):
 if pending_join>=0 or not current_rooms.has(id) or is_instance_valid(team_picker):return
 var room:Dictionary=current_rooms[id]
 if room_nodes[id].get_node("Line/Action/Join").disabled:return
 var choose_waiting:bool=room.state=="waiting" and not room.get("teams",[]).is_empty() and room.get("bots",[]).any(func(n):return int(n)>0)
 if choose_waiting or (room.has("battle_id") and not room.get("returning",false)):
  _open_teams(room)
  return
 _send_join(room)

func _send_join(room:Dictionary,team:=-1):
 pending_join=int(room.id)
 join_timeout=Time.get_ticks_msec()+10000
 LobbyClient.last_error=""
 LobbyClient.join_room(pending_join,int(room.get("battle_id",0)),team)
 row_signature=""
 refresh()

func _open_teams(room:Dictionary):
 picker_room=int(room.id)
 picker_match=int(room.get("battle_id",0))
 team_picker=preload("res://scenes/main_menu/components/reinforcement_dialog.tscn").instantiate()
 add_child(team_picker)
 team_picker.close_requested.connect(_close_teams)
 team_picker.get_node("Form/Actions/Cancel").pressed.connect(_close_teams)
 team_picker.get_node("Form/Actions/Edit").pressed.connect(func():
  _close_teams()
  formation_requested.emit())
 for side in 2:
  _team_card(side).get_node("Join").pressed.connect(_select_team.bind(side))
 _refresh_teams(Session.submitted_formation())
 if not is_instance_valid(team_picker):return
 team_picker.popup_centered()
 for side in 2:
  var button:Button=_team_card(side).get_node("Join")
  if not button.disabled:
   button.grab_focus()
   return
 team_picker.get_node("Form/Actions/Edit").grab_focus()

func _team_card(side:int)->Control:
 return team_picker.get_node("Form/Teams/"+("A" if side==0 else "B")+"/Column")

func _close_teams():
 if not is_instance_valid(team_picker):return
 team_picker.hide()
 team_picker.queue_free()
 team_picker=null
 picker_room=-1
 picker_match=-1

func _refresh_teams(formation:Array):
 if not is_instance_valid(team_picker):return
 var room:Dictionary=current_rooms.get(picker_room,{})
 var waiting:bool=room.get("state")=="waiting"
 if int(room.get("battle_id",0))!=picker_match or (picker_match==0 and not waiting) or room.get("returning",false):
  _close_teams()
  return
 var rules:Dictionary=room.settings
 var reason:=_can_join(room,formation)
 var heading:=tr("编组不符" if reason=="编组不符" else "选择队伍")
 team_picker.get_node("Form/Title").text=heading+"    /    "+str(room.name)
 team_picker.get_node("Form/Rules").text=tr("编组规则")+"   ·   "+tr("仅可使用所属阵营单位" if rules.get("faction",false) else "阵营限制关闭")+"\n"+tr("单位 COST 上限")+"  "+_limit(rules.get("unit_cost_limit",0))+"     /     "+tr("编组 COST 上限")+"  "+_limit(rules.get("formation_cost_limit",0))
 for side in 2:
  var card:=_team_card(side)
  var faction:=Factions.title(Factions.team_key(rules,side))
  card.get_node("Name").text=tr("队伍 A" if side==0 else "队伍 B")+"   ·   "+tr(faction)
  if rules.get("variant")=="breakthrough":card.get_node("Name").text+=" · "+tr("进攻" if side==int(rules.get("attacker",0)) else "防守")
  card.get_node("Count").text=tr("真人 %d · AI %d")%[room.humans[side],room.bots[side]]
  var issues:=Session.formation_issues({"formation":formation,"team":side},rules)
  var available:bool=room.teams.any(func(team):return int(team)==side) and reason in ["","编组不符"]
  var details:Label=card.get_node("Scroll/Details")
  if not available:
   details.text=tr("该队伍已满" if waiting and reason.is_empty() else ("暂无可替换的 AI 席位" if reason in ["","编组不符","不可增援"] else reason))
   details.modulate=Color("aabac8")
  elif not issues.is_empty():
   details.text="\n".join(issues.map(func(issue):return tr(issue)))
   details.modulate=Color("ffaf93")
  else:
   details.text=tr("符合编组规则")
   details.modulate=Color("84e5cf")
  if waiting and available:
   if int(room.humans[side])+int(room.bots[side])>=int(room.capacity)/2:
    details.text=tr("加入后替换一名 AI")+"\n"+details.text
   if not issues.is_empty():details.text+="\n"+tr("可先加入，准备前请调整编组")
  card.get_node("Join").disabled=not available or (not waiting and not issues.is_empty())

func _select_team(side:int):
 # The roster may have changed while this dialog was open.
 _refresh_teams(Session.submitted_formation())
 if not is_instance_valid(team_picker) or pending_join>=0 or _team_card(side).get_node("Join").disabled:return
 var room:Dictionary=current_rooms[picker_room]
 _close_teams()
 _send_join(room,side)

func _can_join(room:Dictionary,formation:Array)->String:
 if room.state=="waiting":
  if room.get("settings",{}).get("briefing",false):return "准备中"
  return "已满员" if int(room.players)>=int(room.capacity) and room.get("teams",[]).is_empty() else ""
 if room.state=="loading" or not room.has("remaining"):return "开场中" if room.state=="loading" or room.has("settings") else "作战中"
 if room.get("returning",false):return ""
 if room.get("played",false):return "已参战"
 if int(room.remaining)<120:return "即将结束"
 if room.get("teams",[]).is_empty():return "不可增援"
 for team in room.teams:
  if Session.formation_issues({"formation":formation,"team":int(team)},room.settings).is_empty():return ""
 return "编组不符"

func _bar_style(color:Color)->StyleBoxFlat:
 var style:=StyleBoxFlat.new()
 style.bg_color=color
 style.content_margin_top=0
 style.content_margin_bottom=0
 return style

func _new_row(id:int)->Control:
 var row=preload("res://scenes/main_menu/components/room_row.tscn").instantiate()
 $Table/Column/Scroll/Rows.add_child(row)

 row.get_node("Line/Action/Join").pressed.connect(_join.bind(id))
 for team in ["A","B"]:
  var bar=row.get_node("Line/Sides/"+team+"/Gauge")
  bar.add_theme_stylebox_override("background",_bar_style(Color("192f47")))
  bar.add_theme_stylebox_override("fill",_bar_style(Color("53d7f3" if team=="A" else "f38f74")))

 return row

func _refresh_rooms():
 $Heading/Server.text=LobbyClient.server_name
 $Heading/Server.tooltip_text=LobbyClient.endpoint
 $Heading/Population.text=tr("在线 %d")%LobbyClient.players+"    /    "+("%d ms"%LobbyClient.latency_ms if LobbyClient.latency_ms>=0 else "—")
 if not LobbyClient.last_error.is_empty():pending_join=-1
 var signature:=JSON.stringify([LobbyClient.rooms,$Heading/Available.button_pressed,pending_join,LobbyClient.last_error,TranslationServer.get_locale()])
 if signature==row_signature:return
 row_signature=signature
 $Status.text=tr(LobbyClient.last_error) if not LobbyClient.last_error.is_empty() else ""
 $Status.visible=not $Status.text.is_empty()
 var rows=$Table/Column/Scroll/Rows
 var formation:=Session.submitted_formation()
 current_rooms.clear()
 var count:=0
 var incompatible:=false
 for room in LobbyClient.rooms:
  # Older servers may still list unfinished maps.
  var map_id: String = room.get("settings",{}).get("map","")
  if not map_id.is_empty() and map_id!=Modes.ADVANCE_MAP and not Session.map_catalog.any(func(item):return item.id==map_id):continue
  var id:=int(room.id)
  current_rooms[id]=room
  if not room_nodes.has(id):room_nodes[id]=_new_row(id)
  var row:Control=room_nodes[id]
  var rules:Dictionary=room.get("settings",{})
  var waiting:bool=room.state=="waiting"
  var live:bool=room.has("remaining")
  var reason:=_can_join(room,formation)
  incompatible=incompatible or reason=="编组不符"
  var action=row.get_node("Line/Action/Join")
  action.disabled=reason not in ["","编组不符"] or pending_join>=0
  row.visible=reason.is_empty() or not $Heading/Available.button_pressed
  if not row.visible:continue
  count+=1
  var map_name:=tr(Modes.ADVANCE_TITLE) if rules.get("map")==Modes.ADVANCE_MAP else ""
  for item in Session.map_catalog:
   if item.id==rules.get("map"):map_name=preload("res://scripts/core/map_rules.gd").map_label(item);break
  var identity=row.get_node("Line/Identity")
  identity.get_node("Main").text=str(room.name)
  identity.get_node("Main").tooltip_text=str(room.name)
  var matchup:=str(rules.get("submode","order"))
  var path:=Modes.from_room(rules)
  var subtitle:=tr(Modes.LABELS[path[2]])
  if matchup in Modes.MATCHUPS:subtitle+=" · "+tr("守序与反抗" if matchup=="order" else "0079")
  identity.get_node("Detail").text=map_name+"  ·  "+subtitle
  identity.get_node("Detail").tooltip_text=map_name+"\n"+Modes.title(path)+"\n"+tr(Modes.LABELS.get(matchup,""))
  var state=row.get_node("Line/State")
  var title=state.get_node("Main")
  var duration:=int(room.get("remaining",rules.get("duration",0)))
  title.text=tr("等待中" if waiting else ("作战中" if live else reason))
  if duration>0:title.text+="   %02d:%02d"%[duration/60,duration%60]
  title.modulate=Color("65e7ca" if waiting else ("69d5ff" if reason.is_empty() else "e6b777"))
  var caps:="COST  %s / %s"%[_limit(rules.get("unit_cost_limit",0)),_limit(rules.get("formation_cost_limit",0))]
  var conditions:=tr("真空") if rules.get("map")=="ORBITAL_FRONT_3BASE" else tr(SKY.get(room.get("weather",""),"晴天"))+" · "+tr(CLOCK.get(room.get("period",""),"白天"))
  state.get_node("Detail").text=conditions if live else caps
  state.tooltip_text=caps
  var humans:Array=room.get("humans",[room.players,0])
  var bots:Array=room.get("bots",[0,0])
  for side in 2:
   var team=row.get_node("Line/Sides/"+("A" if side==0 else "B"))
   var value:float=clampf(float(room.gauge[side])/maxf(1,float(room.initial)),0.0,1.0) if live else float(humans[side]+bots[side])/maxf(1,float(room.capacity)*0.5)
   team.get_node("Gauge").value=100*value
   team.get_node("Count").text=("%d%%  "%roundi(100*value) if live else "")+tr("%d人")%int(humans[side])
   if rules.get("variant")=="breakthrough":
    var attack:bool=side==int(rules.get("attacker",0))
    var status:=("%d%%"%roundi(100*value) if attack else "∞") if live else tr("进攻" if attack else "防守")
    team.get_node("Count").text=status+"  "+tr("%d人")%int(humans[side])
   team.tooltip_text=tr("真人 %d · AI %d")%[humans[side],bots[side]]
  var caption:="加入房间" if waiting else ("返回战局" if room.get("returning",false) else "加入战斗")
  action.text=tr("连接中…" if pending_join==id else (reason if not reason.is_empty() else caption))
  action.theme_type_variation=&"DeployButton" if live and not action.disabled else &"Button"
  action.tooltip_text=caps
  if live and reason.is_empty():action.tooltip_text+="\n"+tr("接管原席位，保留编组和战局进度" if room.get("returning",false) else "接替 AI，直接进入部署")
  if reason=="编组不符":action.tooltip_text=tr("编组规则")+"  ·  "+caps
  row.get_node("Line/Action/Population").text=tr("真人 %d · AI %d")%[humans[0]+humans[1],bots[0]+bots[1]]
 _refresh_teams(formation)
 $Actions/Create.disabled=pending_join>=0
 for id in room_nodes.keys():
  if not current_rooms.has(id):
   var item:Control=room_nodes[id]
   rows.remove_child(item)
   item.queue_free()
   room_nodes.erase(id)
 rows.get_node("Empty").visible=count==0
 rows.get_node("Empty").text=tr("没有符合条件的房间" if not current_rooms.is_empty() else "暂无房间")
 if incompatible and not $Status.visible:
  $Status.text=tr("部分房间限制了阵营或 COST，请调整出击编组")
  $Status.visible=true

func _limit(value)->String:
 return str(int(value)) if int(value)>0 else "∞"
