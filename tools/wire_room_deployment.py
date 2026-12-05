from pathlib import Path
Path('scripts/ui/offline_room.gd').write_text('''extends VBoxContainer
signal start_requested
signal formation_requested
signal leave_requested
const W = preload("res://scripts/ui/menu_widgets.gd")
const Factions = preload("res://scripts/core/faction_rules.gd")
var pages := [0, 0]
@onready var settings: VBoxContainer = $Body/SettingsPanel/SettingsScroll/Settings
func _ready():
 if Session.room.is_empty(): Session.create_room()
 _bind("DurationRow/Duration", [180, 300, 600, 1200], "duration", ["3 分钟", "5 分钟", "10 分钟", "20 分钟"])
 _bind("UnitCostRow/UnitCost", [0, 300, 400, 500, 600, 800, 1000, 1500, 2000], "unit_cost_limit")
 _bind("FormationCostRow/FormationCost", [0, 1000, 1500, 2000, 3000, 4000], "formation_cost_limit")
 _bind("Submode", ["order", "UC0079"], "submode", ["守序 vs 反抗", "UC0079 联邦 vs 吉翁"])
 _bind("FactionRow/Faction", [true, false], "faction", ["开启", "关闭"])
 var capacity: OptionButton = settings.get_node("Capacity")
 for value in [6, 18, 25, 50]: capacity.add_item("每队 %d 席" % value)
 capacity.select([6, 18, 25, 50].find(int(Session.room.get("capacity", 50))))
 capacity.item_selected.connect(func(index):
  Session.room.capacity = [6, 18, 25, 50][index]
  for team in range(2): Session.set_room_count(team, Session.room_count(team))
  pages = [0, 0]; refresh())
 settings.get_node("Details").pressed.connect(func(): capacity.visible = not capacity.visible)
 for team in range(2):
  var column = team_column(team)
  column.get_parent().add_theme_stylebox_override("panel", W.style("0e303e" if team == 0 else "36242e", "346779" if team == 0 else "79505f"))
  column.get_node("Head/Join").pressed.connect(func(): join_team(team))
  column.get_node("Head/Add").pressed.connect(func(): add_ai(team))
  column.get_node("Head/Fill").pressed.connect(func(): Session.set_room_count(team, int(Session.room.get("capacity", 50))); refresh())
  column.get_node("Pagination/Previous").pressed.connect(func(): pages[team] -= 1; refresh())
  column.get_node("Pagination/Next").pressed.connect(func(): pages[team] += 1; refresh())
  for i in range(6):
   column.get_node("Seats/Seat%d" % i).pressed.connect(func():
    if pages[team] * 6 + i >= Session.room_count(team): add_ai(team))
   column.get_node("Seats/Seat%d/Margin/Row/Remove" % i).pressed.connect(func(): remove_ai(team, pages[team] * 6 + i))
 $Actions/Start.pressed.connect(func(): if Session.can_start(): start_requested.emit())
 $Actions/Formation.pressed.connect(func():
  if not Session.formation_issues().is_empty() or Session.room.ready: formation_requested.emit()
  else: Session.room.ready = true; refresh())
 $Actions/Leave.pressed.connect(func(): leave_requested.emit())
 $Actions/RemoveAI.pressed.connect(remove_all_ai)
 refresh()
func team_column(team: int): return get_node("Body/Left/Teams/Team%s/Column" % ("A" if team == 0 else "B"))
func _bind(path: String, values: Array, key: String, titles: Array = []):
 var option: OptionButton = settings.get_node(path)
 for i in range(values.size()): option.add_item(str(titles[i]) if not titles.is_empty() else "不限" if values[i] == 0 else str(values[i]))
 option.select(maxi(0, values.find(Session.room.get(key, values[0]))))
 option.item_selected.connect(func(i): Session.room[key] = values[i]; Session.room.ready = false; refresh())
func add_ai(team: int):
 Session.set_room_count(team, Session.room_count(team) + 1); refresh()
func remove_ai(team: int, index: int):
 if team == int(Session.room.get("player_team", 0)) and index == 0 or index >= Session.room_count(team): return
 Session.set_room_count(team, Session.room_count(team) - 1); refresh()
func remove_all_ai():
 for team in range(2): Session.set_room_count(team, 1 if team == int(Session.room.get("player_team", 0)) else 0)
 pages = [0, 0]; refresh()
func join_team(team: int):
 var old := int(Session.room.get("player_team", 0))
 if old == team or Session.room_count(team) >= int(Session.room.get("capacity", 50)): return
 var previous := Session.room_count(old); var next := Session.room_count(team)
 Session.room.player_team = team; Session.set_room_count(old, previous - 1); Session.set_room_count(team, next + 1)
 Session.post_room_message(Session.pilot_name + " 加入队伍 " + ("A" if team == 0 else "B"), true)
 pages[team] = 0; refresh()
func refresh():
 var capacity := int(Session.room.get("capacity", 50)); var player_team := int(Session.room.get("player_team", 0))
 $Header/Title.text = "离线房间 / " + Session.pilot_name + "的房间"
 $Header/Population.text = "房间人数 %d / %d" % [Session.room_count(0) + Session.room_count(1), capacity * 2]
 $Actions/Start.disabled = not Session.can_start()
 $Actions/Formation.text = "调整编组" if Session.room.ready else "确认编组"
 var issues: Array = Session.formation_issues()
 $Validation.text = " · ".join(issues) if not issues.is_empty() else ""
 $Validation.visible = not issues.is_empty()
 settings.get_node("StrengthRow/Strength").text = str(Session.initial_strength())
 settings.get_node("FactionSummary").text = "◇ A队：%s   ▣ B队：%s\\n%s" % [Factions.title(Factions.team_key(Session.room, 0)), Factions.title(Factions.team_key(Session.room, 1)), "仅可使用所属阵营单位" if Session.room.get("faction", false) else "阵营限制关闭"]
 for team in range(2):
  var count := Session.room_count(team); var column = team_column(team)
  var page_count := int(ceil(capacity / 6.0)); pages[team] = clampi(pages[team], 0, page_count - 1)
  column.get_node("Head/Title").text = "队伍 %s %d / %d  %s" % ["A" if team == 0 else "B", count, capacity, Factions.title(Factions.team_key(Session.room, team))]
  column.get_node("Head/Title").tint = Color("78d7fb") if team == 0 else Color("ff9da9")
  column.get_node("Head/Join").disabled = player_team == team or count >= capacity
  for key in ["Add", "Fill"]: column.get_node("Head/" + key).disabled = count >= capacity
  column.get_node("Pagination/Page").text = "%d / %d" % [pages[team] + 1, page_count]
  column.get_node("Pagination/Previous").disabled = pages[team] == 0
  column.get_node("Pagination/Next").disabled = pages[team] == page_count - 1
  for i in range(6):
   var seat = column.get_node("Seats/Seat%d" % i); var index: int = pages[team] * 6 + i
   seat.visible = index < capacity
   var occupied := index < count; var local := occupied and team == player_team and index == 0
   seat.add_theme_stylebox_override("normal", W.style(("154052" if team == 0 else "51333f") if occupied else ("0e303e" if team == 0 else "36242e"), "427081" if team == 0 else "805764"))
   var row = seat.get_node("Margin/Row")
   row.get_node("Avatar").visible = occupied
   if occupied: row.get_node("Avatar").texture = load("res://assets/pilots/Pilot_EFSF_0079_Common_1.png")
   row.get_node("Info/Name").text = (Session.pilot_name + " · 房主" if local else "AI-Normal[%s%02d]" % ["A" if team == 0 else "B", index]) if occupied else ""
   row.get_node("Info/Status").text = ("★ 房主" if local else "✓ 已准备") if occupied else "+ 空席位"
   row.get_node("Info/Status").modulate = Color("9aeecc") if occupied else Color("7999a9")
   row.get_node("Remove").visible = occupied and not local
''',encoding='utf-8')
p=Path('scripts/deployment_map.gd');s=p.read_text('utf-8').replace('signal base_selected(index)','@export var briefing := false\n@export var thumbnail := false\nsignal base_selected(index)')
s=s.replace('\tfor wall in map.obstacles:', '\tif thumbnail: return\n\tfor wall in map.obstacles:')
a=s.index('\t\tdraw_circle(position_2d, 7, color)');b=s.index('\t\tif float(point.get("progress"',a)
s=s[:a]+'''\t\tif briefing:
\t\t\tvar is_base: bool = point in map.bases
\t\t\tvar radius := 12.0
\t\t\tif is_base: draw_rect(Rect2(position_2d - Vector2.ONE * radius, Vector2.ONE * radius * 2), color)
\t\t\telse: draw_circle(position_2d, radius, Color("29454f")); draw_arc(position_2d, radius, 0, TAU, 32, Color("b4c8ce"), 2)
\t\t\tvar number := str(point.get("number", 1)) if is_base else str(points.find(point) + 1)
\t\t\tdraw_string(get_theme_default_font(), position_2d + Vector2(-5, 6), number, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)
\t\telse:
\t\t\tdraw_circle(position_2d, 7, color)
\t\t\tdraw_string(get_theme_default_font(), position_2d + Vector2(10, 5), str(point.get("name", point.get("id", ""))), HORIZONTAL_ALIGNMENT_LEFT, -1, 15)
''' + s[b:]
s=s.replace('\t\t\tdraw_arc(rect.position + Vector2(point.x, point.y) * factor, 16, 0, TAU, 32, Color.WHITE, 2)', '''\t\t\tvar center := rect.position + Vector2(point.x, point.y) * factor
\t\t\tif briefing:
\t\t\t\tfor x in [-1, 1]:
\t\t\t\t\tfor y in [-1, 1]:
\t\t\t\t\t\tvar corner := center + Vector2(x, y) * 19
\t\t\t\t\t\tdraw_line(corner, corner - Vector2(x * 8, 0), Color("67e5ae"), 2); draw_line(corner, corner - Vector2(0, y * 8), Color("67e5ae"), 2)
\t\t\telse: draw_arc(center, 16, 0, TAU, 32, Color.WHITE, 2)''')
s=s.replace('\tif is_instance_valid(world):\n\t\tfor actor', '\tif is_instance_valid(world) and not briefing:\n\t\tfor actor');p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_screen.gd');s=p.read_text('utf-8')
a=s.index('\t\tbutton.text = "%d ·');b=s.index('\tdeployment.find_child("Confirm"',a)
s=s[:a]+'''\t\tbutton.text = ""
\t\tvar info = button.get_node("Margin/Row/Info")
\t\tinfo.get_node("Name").text = data.unit.name if config.enabled else "未编入"
\t\tinfo.get_node("Cost").text = "⬡ %d  ◷ %d秒" % [Session.loadout_cost(config), Session.loadout_cost(config) / 5]
\t\tvar equipment: Array = []
\t\tfor slot in data.main_slots: equipment.append(str(data.weapons[int(slot)].name))
\t\tinfo.get_node("Equipment").text = " / ".join(equipment)
\t\tinfo.get_node("Status").text = "未配属" if not config.enabled else "再出击 %.0f秒" % (float(ready_at[index]) - world.elapsed) if float(ready_at[index]) > world.elapsed else "状态良好"
\t\tbutton.get_node("Margin/Row/Icon").texture = load(str(data.unit.materials.icon))
\t\tbutton.get_node("Margin").modulate.a = 0.45 if button.disabled else 1.0
\tdeployment.find_child("Confirm", true, false).text = "开始前 %d 秒" % ceili(selection_remaining) if selection_remaining > 0 else "确认出击"
''' + s[b:]
# Explicit equal halves for the three deployment rows, independent of label minimum widths.
s=s.replace('\tdeployment = $Layer/HUD/Deployment','''\tdeployment = $Layer/HUD/Deployment
\tvar widgets = preload("res://scripts/ui/menu_widgets.gd")
\tfor i in range(4):
\t\tvar card = deployment.find_child("Slot%d" % i, true, false)
\t\tcard.add_theme_stylebox_override("normal", widgets.style("102d39", "416472"))
\t\tcard.add_theme_stylebox_override("pressed", widgets.style("174855", "63dadd"))
\t\tcard.add_theme_stylebox_override("disabled", widgets.style("12232c", "35414a"))
\tfor label in ["Title", "Caption"]:
\t\tfor node in deployment.find_children(label, "Label", true, false): node.add_theme_stylebox_override("normal", widgets.style("173d4b", "386575"))''')
p.write_text(s,encoding='utf-8')