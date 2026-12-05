from pathlib import Path
import json,hashlib,shutil
r=Path('.')
(r/'data/factions.json').write_text(json.dumps({'groups':[{'id':'order','name':'守序','members':[{'id':'EFSF','name':'地球联邦军'},{'id':'OMNI','name':'地球联合军'}]},{'id':'rebellion','name':'反抗','members':[{'id':'ZEON','name':'吉翁公国军'},{'id':'ZAFT','name':'扎夫特'}]}]},ensure_ascii=False,indent=2),encoding='utf-8')
(r/'scripts/core/faction_rules.gd').write_text('''extends RefCounted
static var definition: Dictionary = {}
static func data() -> Dictionary:
 if definition.is_empty(): definition = JSON.parse_string(FileAccess.get_file_as_string("res://data/factions.json"))
 return definition
static func matches(tags: Array, key: String) -> bool:
 if key.is_empty(): return true
 for group in data().groups:
  if group.id == key: return group.members.any(func(member): return member.id in tags)
 return key in tags
static func options() -> Array:
 var result: Array = [{"id":"", "name":"全部阵营"}]
 for group in data().groups:
  result.append({"id":group.id, "name":group.name})
  for member in group.members: result.append({"id":member.id, "name":"  └ " + member.name})
 return result
static func team_key(rules: Dictionary, team: int) -> String:
 if rules.get("submode", "order") == "UC0079": return "EFSF" if team == 0 else "ZEON"
 return "order" if team == 0 else "rebellion"
static func title(key: String) -> String:
 for group in data().groups:
  if group.id == key: return group.name
  for member in group.members:
   if member.id == key: return member.name
 return key
''',encoding='utf-8')
p=r/'scripts/core/catalog.gd';s=p.read_text('utf-8').replace('not faction in item.tags','not preload("res://scripts/core/faction_rules.gd").matches(item.tags, faction)');p.write_text(s,encoding='utf-8')
p=r/'scripts/ui/unit_browser.gd';s=p.read_text('utf-8').replace('for title in ["全部阵营", "地球联邦军", "吉翁公国军"]: $Filters/Faction.add_item(title)','for choice in preload("res://scripts/core/faction_rules.gd").options():\n\t\t$Filters/Faction.add_item(choice.name); $Filters/Faction.set_item_metadata($Filters/Faction.item_count - 1, choice.id)').replace('faction = ["", "EFSF", "ZEON"][index]','faction = str($Filters/Faction.get_item_metadata(index))');p.write_text(s,encoding='utf-8')
p=r/'scripts/session.gd';s=p.read_text('utf-8').replace('signal settings_changed','signal settings_changed\nsignal room_chat_changed\nconst Factions = preload("res://scripts/core/faction_rules.gd")\nvar room_messages: Array[String] = []')
s=s.replace('"formation_cost_limit": 0}', '"formation_cost_limit": 0, "capacity": 50, "player_team": 0, "submode": "order"}')
s=s.replace('func can_start() -> bool:', '''func room_count(team: int) -> int:
\treturn int(room.get("team_size" if team == 0 else "enemies", 0))
func set_room_count(team: int, count: int) -> void:
\troom["team_size" if team == 0 else "enemies"] = clampi(count, 1 if team == int(room.get("player_team", 0)) else 0, int(room.get("capacity", 50)))
\troom.ready = false
func initial_strength() -> int:
\treturn 2000 * maxi(1, maxi(room_count(0), room_count(1)))
func post_room_message(message: String, system: bool = false) -> void:
\tvar content := message.strip_edges().left(500)
\tif content.is_empty(): return
\troom_messages.append(("系统: " if system else pilot_name + ": ") + content)
\tif room_messages.size() > 200: room_messages.pop_front()
\troom_chat_changed.emit()

func can_start() -> bool:''')
s=s.replace('func create_room() -> void:\n', 'func create_room() -> void:\n\troom_messages.clear()\n\tpost_room_message(pilot_name + " 加入了房间", true)\n')
s=s.replace('if room.get("faction", false) and not "EFSF" in Catalog.index[config.unit].tags: issues.append("槽 %d 不符合队伍 A 的联邦阵营限制" % (index + 1))','if room.get("faction", false) and not Factions.matches(Catalog.index[config.unit].tags, Factions.team_key(room, int(room.get("player_team", 0)))): issues.append("槽 %d 不符合%s阵营限制" % [index + 1, Factions.title(Factions.team_key(room, int(room.get("player_team", 0))))])')
p.write_text(s,encoding='utf-8')
p=r/'scripts/components/battle_ai.gd';s=p.read_text('utf-8').replace('var faction := "EFSF" if team == 0 else "ZEON"','var faction: String = Session.Factions.team_key(Session.room, team)').replace('not faction in entry.tags','not Session.Factions.matches(entry.tags, faction)');p.write_text(s,encoding='utf-8')
p=r/'scripts/battle_world.gd';s=p.read_text('utf-8').replace('range(clampi(counts[team], 1, 50))','range(clampi(counts[team], 0, 50))').replace('actor.is_player = team == 0 and index == 0','actor.is_player = team == int(Session.room.get("player_team", 0)) and index == 0');p.write_text(s,encoding='utf-8')
# Native chat is shared between the room and deployment page; no network messages are sent.
(r/'scripts/ui/room_chat.gd').write_text('''extends VBoxContainer
func _ready():
 $Compose/Send.pressed.connect(send)
 $Compose/Input.text_submitted.connect(func(_text): send())
 Session.room_chat_changed.connect(refresh); refresh()
func send():
 Session.post_room_message($Compose/Input.text); $Compose/Input.clear()
func refresh(): $History.text = "\\n".join(Session.room_messages)
''',encoding='utf-8')
# Import the original default pilot avatar, without changing any existing image.
f='pilots/Pilot_EFSF_0079_Common_1.png';src=Path('F:/ProjectWar/public/assets')/f;dst=r/'assets'/f;dst.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(src,dst)
p=r/'data/import-manifest.json';d=json.loads(p.read_text('utf-8'));d['files']=[entry for entry in d['files'] if entry['file']!=f];d['files'].append({'file':f,'sha256':hashlib.sha256(dst.read_bytes()).hexdigest()});p.write_text(json.dumps(d,ensure_ascii=False),encoding='utf-8')