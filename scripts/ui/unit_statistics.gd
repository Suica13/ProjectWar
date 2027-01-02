extends RefCounted
static var reference: Dictionary = {}
static func menu_data() -> Dictionary:
 if reference.is_empty(): reference = JSON.parse_string(FileAccess.get_file_as_string("res://data/menu_reference.json"))
 return reference
static func movement(u: Dictionary) -> Array:
 var units = preload("res://scripts/core/mobility_units.gd")
 return [units.panel_speed(units.speed(u,"move")), units.panel_speed(maxf(0,units.speed(u,"boost")+units.equipment_speed_delta(u))), units.panel_turn(maxf(0,units.turn_degrees(u,"move")+units.equipment_turn_delta(u))), units.panel_turn(maxf(0,units.turn_degrees(u,"boost")+units.equipment_turn_delta(u)))]
static func performance(model: Dictionary) -> Array:
 var u: Dictionary = model.unit; var speed := movement(u); var duel: Dictionary = u.get("duel", {})
 return [["耐久", u.stats.hp, menu_data().maxima.hp, ""], ["盾牌耐久", u.get("shield", {}).get("hp", 0), 20000, ""], ["DP 上限", duel.get("dpMax", 1000), 2000, ""], ["步行速度", round(speed[0]), 600, ""], ["推进速度", round(speed[1]), 600, ""], ["费用", model.cost, 1000, ""], ["步行转向", round(speed[2]), 600, ""], ["推进转向", round(speed[3]), 600, ""], ["推进器容量", u.get("boostCapacity", 100), 200, ""], ["推进恢复", duel.get("boostRecoverSpeed", float(u.get("boostCapacity", 100)) / 7.5), 100, "/秒"], ["过热恢复", duel.get("boostOverHeatRecoverSpeed", float(u.get("boostCapacity", 100)) / 5.0), 100, "/秒"]]
static func bonuses(u: Dictionary) -> Array:
 var rows: Array = []
 for pair in [["shooting", "射击加成"], ["melee", "格斗加成"], ["beam", "光束加成"], ["shell", "实弹加成"]]: rows.append([pair[1], u.get("attackBonuses", {}).get(pair[0], 0), 100, "%"])
 for pair in [["shell", "实弹"], ["beam", "光束"], ["melee", "格斗"], ["dp", "DP"], ["sp", "SP"]]:
  var defense: Dictionary = u.get("defenses", {}).get(pair[0], {})
  rows.append([pair[1] + "抗性", defense.get("percent", 0), 100, "%"])
  rows.append([pair[1] + "固定减伤", defense.get("flat", 0), 500, ""])
 for pair in [["ground", "地面"], ["space", "宇宙"], ["water", "水中"], ["air", "空中"], ["atmosphere", "大气层"]]:
  if u.stats.get("adaptability", {}).has(pair[0]): rows.append([pair[1], u.stats.adaptability[pair[0]], 100, "%"])
 return rows
static func axes(u: Dictionary) -> Array:
 var speed := movement(u); var attack: Dictionary = u.get("attackBonuses", {}); var percent := 0.0; var flat := 0.0
 for key in ["shell", "beam", "melee", "dp"]:
  percent += float(u.get("defenses", {}).get(key, {}).get("percent", 0)); flat += float(u.get("defenses", {}).get(key, {}).get("flat", 0))
 return [[[u.stats.hp, 0.8], [u.get("shield", {}).get("hp", 0), 0.2]], [[speed[0], 0.65], [speed[2], 0.35]], [[100 + float(attack.get("shooting", 0)), 0.35], [100 + float(attack.get("beam", 0)), 0.075], [100 + float(attack.get("shell", 0)), 0.075], [100 + float(attack.get("melee", 0)), 0.5]], [[u.get("duel", {}).get("dpMax", 1000), 1.0]], [[percent, 0.7], [flat, 0.3]], [[speed[1], 0.4], [u.get("boostCapacity", 100), 0.4], [u.get("duel", {}).get("boostRecoverSpeed", float(u.get("boostCapacity", 100)) / 7.5), 0.2]]]
static func ratings(u: Dictionary) -> Array:
 var baseline := axes(menu_data().reference); var values := axes(u); var result: Array = []
 for i in range(6):
  var total := 0.0; var weight := 0.0
  for j in range(baseline[i].size()):
   if float(baseline[i][j][0]) <= 0: continue
   weight += float(baseline[i][j][1]); total += float(baseline[i][j][1]) * maxf(0, float(values[i][j][0])) / (3.0 * float(baseline[i][j][0]))
  result.append(round(clampf(100 * total / maxf(weight, 0.001), 0, 100)))
 return result


static func unit_meta(id:String)->Dictionary:
 var catalog=Engine.get_main_loop().root.get_node("Catalog")
 var original:Dictionary=menu_data().units.get(id,{})
 if not catalog.index.get(id,{}).get("authored",false) and not original.is_empty():
  var result = original.duplicate(true)
  result.equipment = " / ".join(catalog.definition(id).data.variants.map(func(v): return str(v.get("name",v.id))))
  return result
 var model=catalog.model({"unit":id});var u:Dictionary=model.unit
 var names=[]
 for variant in catalog.definition(id).data.variants:names.append(str(variant.get("name",variant.id)))
 return {"role":u.get("combatRole",original.get("role","general")),"labels":u.get("tags",[])+u.get("unitTags",[]),"equipment":" / ".join(names),"adaptability":u.stats.get("adaptability",{})}
