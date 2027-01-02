from pathlib import Path
def write(path,text): Path(path).write_text(text,encoding='utf-8')
write('scripts/ui/unit_statistics.gd','''extends RefCounted
static var reference: Dictionary = {}
static func menu_data() -> Dictionary:
 if reference.is_empty(): reference = JSON.parse_string(FileAccess.get_file_as_string("res://data/menu_reference.json"))
 return reference
static func movement(u: Dictionary) -> Array:
 var m: Dictionary = u.get("mobility", {}); var s: Dictionary = u.get("sourceStats", {})
 var scale := float(m.get("worldScale", 240))
 return [float(m.get("moveSpeed", s.get("walkSpeed", 0))) * scale, maxf(0, float(m.get("boostSpeed", s.get("boostSpeed", 0))) * scale + float(u.get("equipmentBoostSpeedPenalty", 0))), maxf(0, float(m.get("moveRotateSpeed", rad_to_deg(float(s.get("turnSpeed", 0))))) + float(u.get("equipmentTurnSpeedPenalty", 0))), maxf(0, float(m.get("boostRotateSpeed", rad_to_deg(float(s.get("turnSpeed", 0))))) + float(u.get("equipmentTurnSpeedPenalty", 0)))]
static func performance(model: Dictionary) -> Array:
 var u: Dictionary = model.unit; var speed := movement(u); var duel: Dictionary = u.get("duel", {})
 return [["耐久", u.stats.hp, 100000, ""], ["EN", u.stats.en, 3000, ""], ["盾牌耐久", u.get("shield", {}).get("hp", 0), 20000, ""], ["DP 上限", duel.get("dpMax", 1000), 2000, ""], ["步行速度", round(speed[0]), 600, ""], ["推进速度", round(speed[1]), 600, ""], ["费用", model.cost, 1000, ""], ["步行转向", round(speed[2]), 360, "°/秒"], ["推进转向", round(speed[3]), 360, "°/秒"], ["推进器容量", u.get("boostCapacity", 100), 200, ""], ["推进消耗", duel.get("boostFuelUsePerSecond", 10), 100, "/秒"], ["推进恢复", duel.get("boostRecoverSpeed", float(u.get("boostCapacity", 100)) / 7.5), 100, "/秒"], ["过热恢复", duel.get("boostOverHeatRecoverSpeed", float(u.get("boostCapacity", 100)) / 5.0), 100, "/秒"]]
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
 return [[[u.stats.hp, 0.8], [u.get("shield", {}).get("hp", 0), 0.2]], [[speed[0], 0.65], [speed[2], 0.35]], [[100 + float(attack.get("shooting", 0)), 0.35], [100 + float(attack.get("beam", 0)), 0.075], [100 + float(attack.get("shell", 0)), 0.075], [100 + float(attack.get("melee", 0)), 0.5]], [[u.stats.en, 1.0]], [[percent, 0.7], [flat, 0.3]], [[speed[1], 0.4], [u.get("boostCapacity", 100), 0.4], [u.get("duel", {}).get("boostRecoverSpeed", float(u.get("boostCapacity", 100)) / 7.5), 0.2]]]
static func ratings(u: Dictionary) -> Array:
 var baseline := axes(menu_data().reference); var values := axes(u); var result: Array = []
 for i in range(6):
  var total := 0.0; var weight := 0.0
  for j in range(baseline[i].size()):
   if float(baseline[i][j][0]) <= 0: continue
   weight += float(baseline[i][j][1]); total += float(baseline[i][j][1]) * maxf(0, float(values[i][j][0])) / (3.0 * float(baseline[i][j][0]))
  result.append(round(clampf(100 * total / maxf(weight, 0.001), 0, 100)))
 return result
''')
write('scripts/ui/unit_radar.gd','''extends Control
var values: Array = [0, 0, 0, 0, 0, 0]
func _ready(): resized.connect(queue_redraw); tooltip_text = "原作基准：RX-78-2 × 3 = 100"
func _draw():
 var center := size / 2; var radius := maxf(20, minf(size.x, size.y) * 0.31)
 var font := get_theme_default_font(); var names := ["耐久", "机动", "攻击", "续航", "防御", "推进"]
 var polygon := PackedVector2Array()
 for level in [0.25, 0.5, 0.75, 1.0]:
  var ring := PackedVector2Array()
  for i in range(7): ring.append(center + Vector2.from_angle(-PI / 2 + i * TAU / 6) * radius * level)
  draw_polyline(ring, Color("315463"), 1, true)
 for i in range(6):
  var dir := Vector2.from_angle(-PI / 2 + i * TAU / 6)
  draw_line(center, center + dir * radius, Color("315463"))
  polygon.append(center + dir * radius * float(values[i]) / 100.0)
  var point := center + dir * (radius + 20)
  draw_string(font, point - Vector2(15, 2), names[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("83e6ee"))
  draw_string(font, point + Vector2(-8, 13), str(int(values[i])), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("83e6ee"))
 draw_colored_polygon(polygon, Color(0.2, 0.8, 0.85, 0.24)); polygon.append(polygon[0]); draw_polyline(polygon, Color("79e5ed"), 1.5, true)
''')
write('scripts/ui/customization_page.gd','''extends VBoxContainer
signal back_requested
signal configuration_changed
const W = preload("res://scripts/ui/menu_widgets.gd")
const Stats = preload("res://scripts/ui/unit_statistics.gd")
var slot := 0
var model: Dictionary = {}
var config: Dictionary = {}
var chosen := 0
var info_tab := 0
var armament_tab := 0
var entries: Array = []
@onready var list = $Body/Equipment/Content/List/Items
@onready var details = $Body/Equipment/Content/Details/Effect/Scroll/Stats
@onready var replacements = $Body/Equipment/Content/Details/Replacement/Scroll/Choices
func _ready():
 $Header/Back.pressed.connect(func(): back_requested.emit())
 for i in range(3):
  $Body/Model/Info/Tabs.get_child(i).pressed.connect(func(): select_info(i))
  $Body/Equipment/Tabs.get_child(i).pressed.connect(func(): armament_tab = i; chosen = 0; refresh_list())
 refresh()
func refresh():
 config = Session.formation[slot]; model = Session.model(config)
 $Header/Title.text = "客制化  单位 %02d / %s" % [slot + 1, model.unit.name]
 $Body/Model/Preview.configure(config)
 $Body/Model/Info/Body/Radar.values = Stats.ratings(model.unit); $Body/Model/Info/Body/Radar.queue_redraw()
 _stat_rows($Body/Model/Info/Body/Performance/Rows, Stats.performance(model))
 _stat_rows($Body/Model/Info/Body/Bonuses/Rows, Stats.bonuses(model.unit))
 select_info(info_tab); refresh_list()
func _stat_rows(parent, rows: Array):
 W.clear(parent)
 for values in rows:
  var line := HBoxContainer.new(); parent.add_child(line)
  var name_label = W.label(values[0], 13); line.add_child(name_label)
  var value_label = W.label(str(values[1]) + values[3], 13); value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; line.add_child(value_label)
  var bar := ProgressBar.new(); bar.custom_minimum_size = Vector2(44, 5); bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER; bar.show_percentage = false; bar.max_value = float(values[2]); bar.value = float(values[1]); line.add_child(bar)
func select_info(index: int):
 info_tab = index
 for i in range(3):
  $Body/Model/Info/Body.get_child(i).visible = i == index
  $Body/Model/Info/Tabs.get_child(i).button_pressed = i == index
func refresh_list():
 W.clear(list); entries.clear()
 for i in range(3): $Body/Equipment/Tabs.get_child(i).button_pressed = i == armament_tab
 if armament_tab == 0:
  for key in ["main_slots", "secondary_slots"]:
   var slots: Array = model.get("edit_" + key, model[key])
   for place in range(slots.size()):
    var index := int(slots[place]); var weapon: Dictionary = model.weapons[index]
    if weapon.get("disabled", false) and not weapon.get("placeholder", false) and not weapon.get("shieldLocked", false): continue
    entries.append({"kind": "weapon", "key": key, "place": place, "index": index, "data": weapon})
  if not model.get("shields", {}).is_empty(): entries.append({"kind": "shield", "data": model.shields.get(model.get("shield_id", ""), {})})
 elif armament_tab == 1:
  for ability in model.unit.get("abilities", []): entries.append({"kind": "skill", "data": ability})
 else:
  for i in range(4): entries.append({"kind": "part", "data": {"name": "零件槽 %d" % (i + 1), "description": "未装备 · 库存中没有可用零件"}})
 for i in range(entries.size()):
  var entry: Dictionary = entries[i]; var d: Dictionary = entry.data; var summary := str(d.get("description", "")); var badge := ""
  if entry.kind == "weapon":
   summary = "伤害 %s · DP %s · 费用 +%s" % [d.get("damage", 0), d.get("nativePayload", {}).get("DpDamage", 0), d.get("costIncrement", 0)]
   badge = "Q" if entry.key == "secondary_slots" else str(entry.place + 1)
  elif entry.kind == "shield": summary = "耐久 %s · 费用 +%s" % [d.get("hp", 0), d.get("costIncrement", 0)]; badge = "盾牌"
  var title := str(d.get("name", "未装备盾牌"))
  var card = W.equipment_card(title, summary, str(d.get("icon", d.get("art", ""))), badge, func(): select_equipment(i))
  list.add_child(card)
 if entries.is_empty():
  W.clear(details); W.clear(replacements); details.add_child(W.label("暂无技能")); return
 chosen = clampi(chosen, 0, entries.size() - 1); select_equipment(chosen)
func select_equipment(index: int):
 chosen = index; W.clear(details); W.clear(replacements)
 for i in range(list.get_child_count()):
  list.get_child(i).add_theme_stylebox_override("normal", W.style("164052" if i == index else "122d39", "65d9ec" if i == index else "3c6576"))
 var entry: Dictionary = entries[index]; var d: Dictionary = entry.data
 var art = W.icon(str(d.get("icon", d.get("art", ""))), Vector2(0, 94)); art.size_flags_horizontal = Control.SIZE_EXPAND_FILL; details.add_child(art)
 details.add_child(W.marquee(str(d.get("name", "未装备盾牌")), 20))
 var grid := GridContainer.new(); grid.columns = 2; details.add_child(grid)
 if entry.kind == "weapon":
  _weapon_stats(grid, d, entry)
  _weapon_options(entry)
 elif entry.kind == "shield":
  W.stat(grid, "耐久", d.get("hp", 0)); W.stat(grid, "费用增加", d.get("costIncrement", 0))
  W.stat(grid, "推进速度修正", d.get("boostSpeedPenalty", 0)); W.stat(grid, "转向修正", str(d.get("turnSpeedPenalty", 0)) + "°/秒")
  for key in d.get("defenses", {}): W.stat(grid, key + " 抗性", str(d.defenses[key]))
  var options: Array = [""] + model.shields.keys()
  for id in options:
   var shield: Dictionary = model.shields.get(id, {}); var equipped: bool = id == model.get("shield_id", "")
   var card = W.equipment_card(str(shield.get("name", "不装备盾牌")), "费用 +%s" % shield.get("costIncrement", 0), str(shield.get("art", "")), "装备中" if equipped else "选择", func(): _set_shield(id))
   card.disabled = equipped; replacements.add_child(card)
 elif entry.kind == "skill":
  details.add_child(W.label(str(d.get("description", ""))))
  W.stat(grid, "类型", d.get("type", "被动")); W.stat(grid, "操作", "双击推进" if d.get("id", "") == "emergency_evasion" else "被动" if d.get("type", "") == "passive" else "F / G / T")
  for key in ["duration", "cooldown", "energyCost", "hpCost", "chargeTime"]:
   if d.has(key): W.stat(grid, {"duration":"持续时间", "cooldown":"冷却", "energyCost":"EN 消耗", "hpCost":"耐久消耗", "chargeTime":"准备时间"}[key], d[key])
 else: details.add_child(W.label(str(d.description)))
 $Body/Equipment/Content/Details/Replacement/Title.text = "可替换盾牌" if entry.kind == "shield" else "可替换武器" if entry.kind == "weapon" else "可用零件" if entry.kind == "part" else "技能说明"
 if entry.kind in ["skill", "part"]: replacements.add_child(W.label("库存为空" if entry.kind == "part" else "机体固有技能"))
func _weapon_stats(grid, w: Dictionary, entry: Dictionary):
 W.stat(grid, "伤害", w.get("damage", 0)); W.stat(grid, "DP", w.get("nativePayload", {}).get("DpDamage", 0))
 W.stat(grid, "绑定装备", "缺少绑定装备" if w.get("binding_unavailable", false) else "无" if not w.get("shieldLocked", false) else "盾牌 / 绑定武器")
 W.stat(grid, "副武器同时开火", "主武器开火时禁止" if w.get("blockWhilePrimaryFiring", false) else "允许")
 W.stat(grid, "推进速度修正", w.get("boostSpeedPenalty", 0)); W.stat(grid, "普通 / 推进转向修正", str(w.get("turnSpeedPenalty", 0)) + "°/秒")
 W.stat(grid, "装备槽位", ("副武器 Q / Tab" if entry.key == "secondary_slots" else "主武器 %d" % (entry.place + 1))); W.stat(grid, "费用增加量", "+%s" % w.get("costIncrement", 0))
 var tuning: Dictionary = w.get("tuning", {})
 var melee: bool = not w.get("combos", []).is_empty()
 var speed := float(w.get("meleeSpeed" if melee else "shootingSpeed", 1.0))
 if melee: speed *= preload("res://scripts/core/unit_balance.gd").melee_speed_multiplier(model.unit)
 W.stat(grid, "格斗速度系数" if melee else "射击速度系数", W.number(speed) + "×")
 for pair in [["interval", "射击间隔"], ["range", "射程"], ["speed", "弹速"], ["reload", "换弹时间"]]:
  if tuning.has(pair[0]): W.stat(grid, pair[1], tuning[pair[0]])
 if w.get("energyMode", "") == "heat":
  for pair in [["perShot", "单发过热"], ["recovery", "过热恢复 / 秒"], ["fullCharge", "满蓄力过热"]]:
   if w.get("heat", {}).has(pair[0]): W.stat(grid, pair[1], str(w.heat[pair[0]]) + "%")
 elif w.get("energyMode", "") == "magazine": W.stat(grid, "弹匣容量", tuning.get("magazine", 0)); W.stat(grid, "换弹 EN", w.get("reloadEnergy", 0))
 else: W.stat(grid, "弹量", "∞")
 W.stat(grid, "射击 EN", w.get("energyCost", 0))
 var types := {"shell":"实弹", "beam":"光束", "melee":"格斗", "meleeShell":"格斗实弹", "meleeBeam":"格斗光束", "explosion":"爆炸"}
 for key in w.get("damageComponents", {}):
  if float(w.damageComponents[key]) > 0: W.stat(grid, "命中 · " + str(types.get(key, key)), w.damageComponents[key])
 for group in ["area", "charged"]:
  var damage: Dictionary = w.get("damageProfile", {}).get(group, {})
  var prefix := "范围" if group == "area" else "满蓄力"
  if damage.has("dp"): W.stat(grid, prefix + " DP", damage.dp)
  for key in damage.get("components", {}): W.stat(grid, prefix + " · " + str(types.get(key, key)), damage.components[key])
 var payload: Dictionary = w.get("nativePayload", {})
 if payload.get("ProjectileExplosionRange", 0) > 0: W.stat(grid, "爆炸范围", maxf(float(payload.get("ProjectileExplosionRange", 0)), float(payload.get("ProjectileBlastRange", 0))) * 2.6)
 for pair in [["chargeSeconds", "蓄力时间"], ["lockSeconds", "锁定时间"], ["partBreakModifier", "部位破坏倍率"]]:
  if w.has(pair[0]): W.stat(grid, pair[1], w[pair[0]])
 if w.get("category", "") == "missile": W.stat(grid, "导弹耐久", w.get("projectile", {}).get("hp", 100))
 if w.get("type", "") == "melee":
  W.stat(grid, "格斗段数", maxi(1, w.get("combos", []).size()))
  W.stat(grid, "首段推进格斗提速", "+%s%%" % W.number(w.get("boostLungeSpeedPercent", 112.5 if w.has("meleeCharge") else 75)))
  W.stat(grid, "首段额外热量", w.get("boostLungeHeat", 25))
 for pair in [["lungeDistance", "突进距离"], ["lungeDuration", "突进时间"], ["halfAngleDegrees", "攻击半角"]]:
  if w.get("meleeMotion", {}).has(pair[0]): W.stat(grid, pair[1], w.meleeMotion[pair[0]])
 if w.get("counter", {}).get("enabled", false):
  W.stat(grid, "反击分支", w.counter.get("branch", "")); W.stat(grid, "反击伤害倍率", w.counter.get("damageMultiplier", 1))
  W.stat(grid, "反击架势", "左键发动 / 再次左键取消"); W.stat(grid, "受格斗伤害 / DP", "25% / 25%")
func _weapon_options(entry: Dictionary):
 var options: Array = model.get("secondary_options" if entry.key == "secondary_slots" else "main_options", [])
 if entry.place >= options.size(): replacements.add_child(W.label("固定武装，不可替换")); return
 var occupied: Array = model.get("edit_main_slots", model.main_slots) + model.get("edit_secondary_slots", model.secondary_slots)
 for raw in options[entry.place]:
  var index := int(raw); var w: Dictionary = model.weapons[index]
  var equipped: bool = index == entry.index; var locked: bool = w.get("binding_unavailable", false) or w.get("disabled", false) and not w.get("placeholder", false)
  var state := "装备中" if equipped else "缺少绑定装备" if locked else "其他槽已装备" if index in occupied else "选择"
  var card = W.equipment_card(str(w.name), "费用 +%s" % w.get("costIncrement", 0), str(w.get("icon", "")), state, func(): _replace(entry.key, entry.place, index))
  card.disabled = equipped or locked or index in occupied; replacements.add_child(card)
func _replace(key: String, place: int, index: int):
 var selected: Array = model.get("edit_" + key, model[key]).duplicate(); selected[place] = index
 Session.formation[slot][key] = selected; _save(); refresh()
func _set_shield(id: String):
 Session.formation[slot].shield_id = id; Session.formation[slot].shield = not id.is_empty(); _save(); refresh()
func _save():
 Session.save_profile()
 if not Session.room.is_empty(): Session.room.ready = false
 configuration_changed.emit()
''')
