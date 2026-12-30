extends RefCounted
const Modes := preload("res://scripts/core/battle_modes.gd")
const PATH := "res://data/tasks.json"
static var cached: Array = []
static var initialized := false
const FALLBACK := [{"id":"debut","faction":"EFSF","title":"首秀","description":"驾驶单位完成首场作战。","objectives":[{"kind":"kill","player_unit":"any","weapon":"any","metric":"kills","target":"any","amount":6}],"rewards":[{"kind":"credits","amount":3000}],"modes":[],"submodes":[],"factions":[],"eras":[],"requires":[],"trust_level":1,"accept_rewards":[]}]
static func all() -> Array:
 if initialized: return cached
 var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH)) if FileAccess.file_exists(PATH) else null
 cached = parsed if parsed is Array else FALLBACK.duplicate(true)
 initialized = true
 return cached
static func reload() -> void:
 initialized = false
 all()
static func by_id(id: String) -> Dictionary:
 for task in all():
  if str(task.get("id","")) == id: return task
 return {}
static func unit_name(id: String) -> String:
 return str(Catalog.index.get(id,{}).get("name",id))
static func selector_text(selector: String, value: String) -> String:
 match selector:
  "unit": return unit_name(value)
  "cost": return "COST " + value
  "cost_min": return "COST " + value + "以上"
  "cost_max": return "COST " + value + "以下"
  "role":
   var roles=preload("res://scripts/core/unit_roles.gd")
   var index=roles.IDS.find(value)
   return (str(roles.LABELS[index]) if index>=0 else value) + "属性"
  "building": return "主基地"
 return "任意单位"
static func conditions_text(task: Dictionary) -> String:
 var filters := Modes.task_filters(task)
 var labels := {"EFSF":"地球联邦军","ZEON":"吉翁公国军","AEUG":"阿纳海姆电子公司"}
 var values := []
 for key in Modes.FILTERS + ["matchups","factions","eras"]:
  var names := PackedStringArray()
  for value in filters.get(key,[]): names.append(str(Modes.LABELS.get(value,labels.get(value,value))))
  values.append("任意" if names.is_empty() else "、".join(names))
 return "主要模式  %s    次要模式  %s\n子模式  %s    阵营对阵  %s\n出击阵营  %s    年代  %s" % values

static func objective_text(item: Dictionary) -> String:
 var kind := str(item.get("kind","kill"))
 var count := str(int(item.get("amount",1)))
 var target := selector_text(str(item.get("target","any")),str(item.get("target_value","")))
 if kind == "kill":
  var metric := str(item.get("metric","kills"))
  var action := "累计造成 " + count + " 点伤害" if metric == "damage" else ("击破或助攻 " if metric == "kills_assists" else "击破 ") + count + " 个"
  var player := selector_text(str(item.get("player_unit","any")),str(item.get("player_value","")))
  var weapon := str(item.get("weapon","any"))
  weapon = {"machine_gun":"机枪","beam_rifle":"光束步枪","bazooka":"火箭筒","cannon":"加农炮","missile":"导弹","melee":"格斗武器","sniper":"狙击武器","grenade":"手榴弹"}.get(weapon,weapon)
  return "驾驶 " + player + "，" + ("使用 " + weapon + "，" if weapon != "any" else "") + action + target
 if kind == "match":
  return "驾驶 " + selector_text(str(item.get("player_unit","any")),str(item.get("player_value",""))) + "，" + {"capture":"占领中据点","win":"胜利","complete":"完成对局"}.get(str(item.get("metric","capture")),"对局") + " " + count + " 次"
 return ("拥有 " + count + " 台" if str(item.get("metric","own")) == "own" else "练度达 Lv." + count) + " " + target
static func reward_text(item: Dictionary) -> String:
 var names := {"credits":"资金","materials":"物资","unit_stock":"单位库存","unit_unlock":"解锁购买","technology_flag":"科技条件","hangar_capacity":"格纳库容量","part":"零件","technology_points":"科技点"}
 var id := str(item.get("id",""))
 if str(item.get("kind","")) in ["unit_stock","unit_unlock"]: id = unit_name(id)
 if str(item.get("kind","")) == "technology_points": id = str(item.get("faction",""))
 return str(names.get(str(item.get("kind","")),"奖励")) + " " + id + " x" + str(int(item.get("amount",1)))
