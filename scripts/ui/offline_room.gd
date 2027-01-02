extends VBoxContainer
signal start_requested
signal formation_requested
signal leave_requested
const W = preload("res://scripts/ui/menu_widgets.gd")
const Factions = preload("res://scripts/core/faction_rules.gd")
const Modes = preload("res://scripts/core/battle_modes.gd")
const CONTRACT_MODE_AVAILABLE := false
@export var online_mode := false
signal navigate(page: String)
var briefing_panel
var bindings := {}
var pages := [0, 0]
var invalid_formation := false
@onready var settings: VBoxContainer = $Body/SettingsPanel/SettingsScroll/Settings
@onready var mode_picker = settings.get_node("Modes")
func _ready():
 if online_mode:
  project_online_room()
  LobbyClient.room_changed.connect(online_refresh)
  LobbyClient.changed.connect(online_refresh)
  LobbyClient.problem.connect(func(message):
   if message.begins_with("目标地图"):
    var dialog:=AcceptDialog.new();dialog.dialog_text=message;add_child(dialog);dialog.popup_centered();dialog.confirmed.connect(dialog.queue_free))
 if Session.room.is_empty(): Session.create_room()
 Session.room.ai_difficulty = Session.room.get("ai_difficulty", "hard")
 var maps := OptionButton.new(); maps.name = "MapSelector"
 settings.add_child(maps); settings.move_child(maps,settings.get_node("MapName").get_index())
 for item in Session.map_catalog: maps.add_item(preload("res://scripts/core/map_rules.gd").map_label(item))
 for index in range(Session.map_catalog.size()):
  if Session.map_catalog[index].id == Session.room.get("map", "NEWCITY_01"): maps.select(index)
 maps.item_selected.connect(func(index):
  if online_mode: configure({"map":Session.map_catalog[index].id}); return
  Session.select_map(Session.map_catalog[index].id)
  settings.get_node("MapName").text = Session.city.name
  refresh())
 Session.select_map(Session.room.get("map", "NEWCITY_01"))
 settings.get_node("MapName").text = Session.city.name
 _bind("DurationRow/Duration", [180, 300, 600, 1200], "duration", ["3 分钟", "5 分钟", "10 分钟", "20 分钟"])
 _bind("UnitCostRow/UnitCost", [0, 200, 250, 300, 350, 400, 450, 500, 550, 600, 650, 700, 750, 800, 900, 1000, 1250, 1500, 2000], "unit_cost_limit")
 _bind("FormationCostRow/FormationCost", [0, 500, 750, 1000, 1250, 1500, 1750, 2000, 2500, 3000, 4000, 5000, 6000], "formation_cost_limit")
 mode_picker.selection_changed.connect(_mode_changed)
 var matchup: OptionButton = settings.get_node("Matchup")
 for key in Modes.MATCHUPS: matchup.add_item(Modes.LABELS[key])
 matchup.item_selected.connect(func(index): change_submode(Modes.MATCHUPS[index]))
 _bind("FactionRow/Faction", [true, false], "faction", ["开启", "关闭"])
 _bind("AttackerRow/Attacker", [0, 1], "attacker", ["A 队进攻", "B 队进攻"])
 _bind("FogRow/FogOfWar", [false, true], "fog_of_war", ["禁用", "启用"])
 _bind("AIDifficultyRow/AIDifficulty", ["easy", "normal", "hard"], "ai_difficulty", ["简单", "普通", "困难"])
 settings.get_node("Details").pressed.connect(func():
  settings.get_node("AIDifficultyRow").visible = not settings.get_node("AIDifficultyRow").visible)
 for team in range(2):
  var column = team_column(team)
  column.get_node("Head/Join").pressed.connect(func(): join_team(team))
  column.get_node("Head/Add").pressed.connect(func(): add_ai(team))
  column.get_node("Head/Fill").pressed.connect(func():
   if online_mode: LobbyClient.send({"type":"ai","action":"fill","team":team}); return
   Session.set_room_count(team, int(Session.room.get("capacity", 50))); refresh())
  column.get_node("Pagination/Previous").pressed.connect(func(): pages[team] -= 1; refresh())
  column.get_node("Pagination/Next").pressed.connect(func(): pages[team] += 1; refresh())
  for i in range(6):
   column.get_node("Seats/Seat%d" % i).pressed.connect(func():
    if pages[team] * 6 + i >= Session.room_count(team): add_ai(team))
   column.get_node("Seats/Seat%d/Margin/Row/Remove" % i).pressed.connect(func(): remove_ai(team, pages[team] * 6 + i))
 $Actions/Start.pressed.connect(func():
  if not mode_picker.available() and Session.room.get("submode")!="expedition":return
  if mode_picker.selected_path!=Modes.from_room(Session.room):return
  if Session.room.get("submode")=="expedition" and not CONTRACT_MODE_AVAILABLE:return
  if Session.room.get("submode")=="expedition":
   if online_mode:
    if Session.room.is_host:LobbyClient.send({"type":"briefing","open":true})
   else:
    Session.room.mission_seed=randi();Session.room.briefing=true;Session.room.entry=0
    Session.select_map(Session.room.map);refresh()
   return
  if not Session.formation_issues().is_empty():GameAudio.cue("error");refresh();return
  if online_mode:
   if Session.room.get("is_host", true): LobbyClient.start_battle()
   else: LobbyClient.set_ready(not Session.room.ready)
   return
  if not Session.room.get("is_host", true): Session.room.ready = not Session.room.ready; refresh()
  elif Session.can_start(): start_requested.emit())
 $Actions/Formation.pressed.connect(func(): formation_requested.emit())
 $Actions/Leave.pressed.connect(func(): leave_requested.emit())
 $Actions/RemoveAI.pressed.connect(remove_all_ai)
 refresh()
func team_column(team: int): return get_node("Body/Left/Teams/Team%s/Column" % ("A" if team == 0 else "B"))
func _bind(path: String, values: Array, key: String, titles: Array = []):
 var option: OptionButton = settings.get_node(path)
 for i in range(values.size()): option.add_item(str(titles[i]) if not titles.is_empty() else "不限" if values[i] == 0 else str(values[i]))
 option.select(maxi(0, values.find(Session.room.get(key, values[0]))))
 bindings[path] = {"key":key,"values":values}
 option.item_selected.connect(func(i):
  if online_mode: configure({key:values[i]}); return
  Session.room[key] = values[i]; Session.room.ready = false
  if key=="attacker":Session.select_map(Session.room.map)
  refresh())
func _mode_changed():
 if mode_picker.available():
  var changes: Dictionary = {}
  if Session.room.get("submode")=="expedition":changes.submode="order"
  if mode_picker.selected_path[2]!=Session.room.get("variant","base_assault"):changes.variant=mode_picker.selected_path[2]
  if not changes.is_empty():
   if online_mode:configure(changes)
   else:
    Session.room.merge(changes,true)
    Session.room.ready=false
    if changes.has("submode"):Session.room.briefing=false
    Session.select_map(Session.map_catalog[settings.get_node("MapSelector").selected].id)
 refresh()

func change_submode(value: String):
 if online_mode and not Session.room.get("is_host",true):return
 if value not in Modes.MATCHUPS and value!="expedition":return
 if value=="expedition" and not CONTRACT_MODE_AVAILABLE:return
 if online_mode: configure({"submode":value}); return
 Session.room.submode=value; Session.room.briefing=false; Session.room.ready=false
 if value=="expedition":
  Session.room.team_size=1; Session.room.enemies=0; Session.room.player_team=0; Session.room.faction=false
 Session.select_map(Session.room.map)
 refresh()

func refresh_modes():
 var editable: bool = not online_mode or (Session.room.get("is_host",true) and LobbyClient.room.get("state","waiting")=="waiting")
 mode_picker.project(Session.room,editable,not online_mode or LobbyClient.supports_breakthrough)
 var advancing:bool=mode_picker.selected_path[2]=="breakthrough"
 settings.get_node("AttackerRow").visible=advancing
 settings.get_node("AdvanceRules").visible=advancing
 settings.get_node("AdvanceRules").text=tr("每阶段 +%d 战力 · 防守无限，维修 ×%.1f")%[Modes.REINFORCEMENTS,Modes.DEFENDER_REPAIR]+"\nCOST  "+" → ".join(Modes.COST_LIMITS)
 if advancing:
  settings.get_node("AdvanceRules").text+="\n"+tr("同时占领两点推进，守方须在 %d 秒内撤退。")%int(Modes.RETREAT_SECONDS)
 settings.get_node("MapName").text=Session.city.name
 var matchup:OptionButton=settings.get_node("Matchup")
 matchup.select(maxi(0,Modes.MATCHUPS.find(Session.room.get("submode","order"))))
 matchup.disabled=not editable or not mode_picker.available()
 settings.get_node("MatchupLabel").visible=mode_picker.selected_path[0]=="skirmish"
 matchup.visible=settings.get_node("MatchupLabel").visible

func add_ai(team: int):
 if Session.room.get("submode")=="expedition":return
 if online_mode: LobbyClient.send({"type":"ai","action":"add","team":team}); return
 Session.set_room_count(team, Session.room_count(team) + 1); refresh()

# Keep the network's seat order intact. An incoming player can take the
# last AI seat, but their card and its remove action use the same front row.
func _team_roster(team: int) -> Array:
 var players := []
 var bots := []
 for member in LobbyClient.room.get("members", []):
  if int(member.team) != team: continue
  if member.get("bot", false): bots.append(member)
  else: players.append(member)
 players.append_array(bots)
 return players

func remove_ai(team: int, index: int):
 if online_mode:
  var members := _team_roster(team)
  if index<members.size():
   var member:Dictionary=members[index]
   if member.get("bot",false):LobbyClient.send({"type":"ai","action":"remove","id":member.id})
   else:LobbyClient.kick_member(int(member.id))
  return
 if team == int(Session.room.get("player_team", 0)) and index == 0 or index >= Session.room_count(team): return
 Session.set_room_count(team, Session.room_count(team) - 1); refresh()
func remove_all_ai():
 if online_mode: LobbyClient.send({"type":"ai","action":"clear"}); return
 for team in range(2): Session.set_room_count(team, 1 if team == int(Session.room.get("player_team", 0)) else 0)
 pages = [0, 0]; refresh()
func join_team(team: int):
 if online_mode: LobbyClient.set_team(team); return
 var old := int(Session.room.get("player_team", 0))
 if old == team or Session.room_count(team) >= int(Session.room.get("capacity", 50)): return
 var previous := Session.room_count(old); var next := Session.room_count(team)
 Session.room.player_team = team; Session.set_room_count(old, previous - 1); Session.set_room_count(team, next + 1)
 Session.post_room_message(Session.pilot_name + " 加入队伍 " + ("A" if team == 0 else "B"), true)
 pages[team] = 0; refresh()
func refresh():
 refresh_modes()
 $Actions/Summary.text = Modes.title(mode_picker.selected_path) + " · " + tr(str(Session.city.name))
 var capacity := int(Session.room.get("capacity", 50)); var player_team := int(Session.room.get("player_team", 0))
 $Header/Title.text = "离线房间 / " + Session.pilot_name + "的房间"
 $Header/Population.text = "房间人数 %d / %d" % [Session.room_count(0) + Session.room_count(1), capacity * 2]
 $Actions/Start.text = "开始作战" if Session.room.get("is_host", true) else ("取消准备" if Session.room.ready else "准备")
 $Actions/Start.disabled = not Session.can_start() if Session.room.get("is_host", true) else not Session.formation_issues().is_empty()
 $Actions/Formation.text = "确认编组"
 var issues: Array = Session.formation_issues()
 invalid_formation = not issues.is_empty()
 $Actions/Validation.text = " · ".join(issues) if not issues.is_empty() else ""
 $Actions/Validation.visible = not issues.is_empty()
 settings.get_node("StrengthRow/Strength").text = str(Session.initial_strength())
 settings.get_node("FactionSummary").text = "◇ A队：%s   ▣ B队：%s\n%s" % [Factions.title(Factions.team_key(Session.room, 0)), Factions.title(Factions.team_key(Session.room, 1)), "仅可使用所属阵营单位" if Session.room.get("faction", false) else "阵营限制关闭"]
 for team in range(2):
  var count := Session.room_count(team); var column = team_column(team)
  var page_count := int(ceil(capacity / 6.0)); pages[team] = clampi(pages[team], 0, page_count - 1)
  column.get_node("Head/Title").text = "队伍 %s %d / %d  %s" % ["A" if team == 0 else "B", count, capacity, Factions.title(Factions.team_key(Session.room, team))]
  if mode_picker.selected_path[2]=="breakthrough":
   column.get_node("Head/Title").text=("A" if team==0 else "B")+" · "+tr("进攻" if team==int(Session.room.get("attacker",0)) else "防守")+"  %d / %d  "%[Session.room_count(team),capacity]+tr(Factions.title(Factions.team_key(Session.room,team)))
  column.get_node("Head/Title").tint = Color("78d7fb") if team == 0 else Color("ff9da9")
  var swappable:bool = online_mode and LobbyClient.room.get("members",[]).any(func(m):return int(m.team)==team and m.get("bot",false))
  column.get_node("Head/Join").disabled = player_team == team or (count >= capacity and not swappable)
  for key in ["Add", "Fill"]: column.get_node("Head/" + key).disabled = count >= capacity
  column.get_node("Pagination/Page").text = "%d / %d" % [pages[team] + 1, page_count]
  column.get_node("Pagination/Previous").disabled = pages[team] == 0
  column.get_node("Pagination/Next").disabled = pages[team] == page_count - 1
  for i in range(6):
   var seat = column.get_node("Seats/Seat%d" % i); var index: int = pages[team] * 6 + i
   seat.visible = index < capacity
   var occupied := index < count; var local := occupied and team == player_team and index == 0
   seat.theme_type_variation = (&"AllySeat" if team == 0 else &"EnemySeat") if occupied else &""
   var row = seat.get_node("Margin/Row")
   row.get_node("Avatar").visible = occupied
   if occupied: row.get_node("Avatar").texture = preload("res://scripts/ui/avatar_picker.gd").portrait() if local else load("res://assets/pilots/Pilot_EFSF_0079_Common_1.png")
   row.get_node("Info/Name").auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
   row.get_node("Info/Name").text = (tr("%s · 房主") % Session.pilot_name if local else "AI-Normal[%s%02d]" % ["A" if team == 0 else "B", index]) if occupied else ""
   row.get_node("Info/StatusRow/Status").text = ("★ 房主" if local else "✓ 已准备") if occupied else "+ 空席位"
   row.get_node("Info/StatusRow/Status").modulate = Color("9aeecc") if occupied else Color("7999a9")
   row.get_node("Remove").visible = occupied and not local
 if online_mode: refresh_online_controls()
 var coop:bool=Session.room.get("submode")=="expedition"
 team_column(1).get_parent().visible=not coop
 for key in ["Join","Add","Fill"]:team_column(0).get_node("Head/"+key).visible=not coop
 $Actions/RemoveAI.visible=not coop
 for path in ["DurationRow","StrengthRow","FactionRow","FactionSummary"]:settings.get_node(path).visible=not coop
 settings.get_node("MapSelector").visible=not coop and mode_picker.selected_path[2]!="breakthrough"
 if mode_picker.selected_path[0]!="skirmish":
  for key in ["FactionRow","FactionSummary","StrengthRow"]:settings.get_node(key).hide()
 elif mode_picker.selected_path[2]=="breakthrough":settings.get_node("StrengthRow").hide()
 if coop:
  $Actions/Summary.text=Modes.title(mode_picker.selected_path)
  settings.get_node("MapName").text="边境随机战区"
  team_column(0).get_node("Head/Title").text="队伍 1　%d 人"%Session.room_count(0)
  $Header/Population.text="小队成员　%d / 5 人"%Session.room_count(0)
  $Actions/Start.text="进入作战简报" if Session.room.get("is_host",true) else "等待房主进入简报"
  $Actions/Start.disabled=not CONTRACT_MODE_AVAILABLE or not Session.room.get("is_host",true)
 if not mode_picker.available() and not (coop and CONTRACT_MODE_AVAILABLE):
  $Actions/Start.disabled=true
  $Actions/Start.text="暂未开放"
  $Actions/Summary.text=Modes.title(mode_picker.selected_path)
 elif mode_picker.selected_path!=Modes.from_room(Session.room):
  $Actions/Start.disabled=true
 $Actions/Summary.tooltip_text=$Actions/Summary.text
 if coop and CONTRACT_MODE_AVAILABLE and Session.room.get("briefing",false):
  if not is_instance_valid(briefing_panel):
   briefing_panel=preload("res://scripts/ui/expedition_briefing.gd").new()
   briefing_panel.room_page=self
   add_child(briefing_panel)
  briefing_panel.refresh()
 elif is_instance_valid(briefing_panel):
  briefing_panel.queue_free();briefing_panel=null
 for child in get_children():
  if child!=briefing_panel and child is Control and child.name in ["Body","Header","Actions"]:child.visible=not is_instance_valid(briefing_panel)

func configure(changes: Dictionary):
 LobbyClient.send({"type":"configure","settings":changes})
func project_online_room():
 var room: Dictionary = LobbyClient.room
 if room.is_empty(): return
 Session.room = room.get("settings", {}).duplicate(true)
 Session.room.ai_difficulty = Session.room.get("ai_difficulty", "hard")
 Session.room.online = true
 Session.room.capacity = int(room.capacity) if Session.room.get("submode")=="expedition" else int(room.capacity) / 2
 Session.room.is_host = int(room.host) == LobbyClient.peer_id
 Session.room.team_size = 0; Session.room.enemies = 0
 Session.room.player_team = 0; Session.room.ready = false
 for member in room.members:
  if int(member.team) == 0: Session.room.team_size += 1
  else: Session.room.enemies += 1
  if int(member.id) == LobbyClient.peer_id:
   Session.room.player_team = int(member.team); Session.room.ready = member.ready
 Session.select_map(Session.room.get("map", "NEWCITY_01"))
func online_refresh():
 if not LobbyClient.battle.is_empty():return
 if LobbyClient.state == "reconnecting":
  $Actions/Validation.text="连接中断，正在自动重连…";$Actions/Validation.show();return
 if LobbyClient.room.is_empty() or LobbyClient.state != "connected":
  Session.room = {}
  navigate.emit("room_browser" if LobbyClient.state == "connected" else "server_browser")
  return
 project_online_room()
 if not LobbyClient.last_error.is_empty() and mode_picker.available():mode_picker.active_path=[]
 refresh()
func refresh_online_controls():
 var room: Dictionary = LobbyClient.room
 if room.is_empty(): return
 var host: bool = int(room.host) == LobbyClient.peer_id
 $Header/Title.text = "多人房间 / " + str(room.name)
 var awaiting_results:bool = host and room.members.any(func(m):return m.get("settling",false))
 $Actions/Start.disabled = room.state!="waiting" or awaiting_results or not Session.formation_issues().is_empty()
 $Actions/Start.tooltip_text = tr("请等待其他玩家完成结算") if awaiting_results else ""
 $Actions/RemoveAI.disabled = not host or room.state!="waiting"
 $Actions/Summary.text += " · " + ("房主权威" if room.get("authority_mode","host")=="host" else "服务端权威")
 var issues: Array = Session.formation_issues()
 invalid_formation = not issues.is_empty()
 $Actions/Validation.text = " / ".join(issues) if not issues.is_empty() else LobbyClient.last_error
 $Actions/Validation.tooltip_text = $Actions/Validation.text
 $Actions/Validation.visible = not $Actions/Validation.text.is_empty()
 settings.get_node("MapName").text = Session.city.name
 for path in bindings:
  var binding: Dictionary = bindings[path]
  var option: OptionButton = settings.get_node(path)
  option.select(maxi(0,binding.values.find_custom(func(value):return value==Session.room.get(binding.key,binding.values[0]))))
  option.disabled = not host
 var maps: OptionButton = settings.get_node("MapSelector")
 maps.disabled = not host
 for index in range(Session.map_catalog.size()):
  if Session.map_catalog[index].id == Session.room.get("map"): maps.select(index)
 for team in range(2):
  var members := _team_roster(team)
  var column = team_column(team)
  for action in ["Add","Fill"]:
   column.get_node("Head/"+action).disabled = not host or room.state!="waiting" or members.size()>=int(Session.room.capacity)
  for i in range(6):
   var index: int = pages[team]*6+i
   var row = column.get_node("Seats/Seat%d/Margin/Row" % i)
   row.get_node("Remove").visible = false
   row.get_node("Info/StatusRow/Ping").text = ""
   if index >= members.size(): continue
   var member: Dictionary = members[index]
   row.get_node("Avatar").texture=LobbyClient.room_portrait(str(member.get("portrait","")))
   row.get_node("Remove").visible = host and int(member.id)!=LobbyClient.peer_id and room.state=="waiting" and not member.get("settling",false)
   var owner: bool = int(member.id)==int(room.host)
   row.get_node("Info/Name").auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
   row.get_node("Info/Name").text = tr("%s · 房主") % str(member.name) if owner else str(member.name)
   var status: Label = row.get_node("Info/StatusRow/Status")
   var connected: bool = member.get("connected", true)
   var settling:bool = member.get("settling",false)
   if not connected:status.text = "连接中断"
   elif settling:status.text = "结算中"
   elif owner:status.text = "★ 房主"
   else:status.text = "✓ 已准备" if member.ready else "未准备"
   status.modulate = Color("ffd447") if connected and (settling or (not owner and not member.ready)) else Color("9aeecc")

   var latency:int=int(member.get("ping",-1))
   var ping_label:Label=row.get_node("Info/StatusRow/Ping")
   ping_label.text = "AI" if member.get("bot",false) else ("OFFLINE" if member.get("connected",true)==false else ("%d ms" % latency if latency>=0 else "-- ms"))
   ping_label.modulate=Color("9aeecc") if latency<100 else (Color("ffd477") if latency<200 else Color("ff858d"))

func _process(_delta: float) -> void:
 var invalid: bool = invalid_formation
 $Actions/Formation.self_modulate = Color(1, 0.8, 0.3, 0.65 + 0.35 * sin(Time.get_ticks_msec() * 0.006)) if invalid else Color.WHITE
