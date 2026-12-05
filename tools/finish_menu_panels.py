from pathlib import Path
p=Path('tools/import-menu-reference.mjs');s=p.read_text('utf-8').replace('keys.map(k=>[k,u[k]??{}])','keys.filter(k=>u[k]!==undefined).map(k=>[k,u[k]])');p.write_text(s,encoding='utf-8')
p=Path('scripts/ui/unit_browser.gd');s=p.read_text('utf-8');s=s.replace('var faction := ""','const Stats = preload("res://scripts/ui/unit_statistics.gd")\nvar faction := ""\nvar era := ""')
s=s.replace('for title in ["全部类型", "机动战士", "车辆", "飞机", "舰船"]:', 'for title in ["全部年代", "UC_0079_T1"]: $Filters/Era.add_item(title)\n\tfor title in ["全部属性", "泛用", "突击", "支援", "机动战士", "车辆", "飞机", "舰船"]:')
s=s.replace('["", "mech", "tank", "aircraft", "ship"][index]','["", "general", "raid", "support", "mech", "tank", "aircraft", "ship"][index]')
s=s.replace('kind.is_empty() or item.vehicle == kind','kind.is_empty() or item.vehicle == kind or Stats.menu_data().units[item.id].role == kind')
s=s.replace('row.get_node("Row/Info/Tags").text = "%s · %s" % ["地球联邦军" if "EFSF" in entry.tags else "吉翁公国军", entry.id]','var meta: Dictionary = Stats.menu_data().units[entry.id]\n\t\tvar role_name: String = {"general":"泛用", "raid":"突击", "support":"支援"}.get(meta.role, "一般")\n\t\trow.get_node("Row/Info/Tags").text = " · ".join(meta.labels) + " · " + role_name')
s=s.replace('if not str(entry.icon).is_empty():', 'row.get_node("Row/Info/Equipment").text = str(entry.kits[0].name)\n\t\tvar terrain: Dictionary = meta.adaptability\n\t\trow.get_node("Row/Info/Cost").text += " · " + ("地面 " if float(terrain.get("ground", 0)) >= 90 else "") + ("宇宙" if float(terrain.get("space", 0)) >= 90 else "")\n\t\tif not str(entry.icon).is_empty():')
p.write_text(s,encoding='utf-8')
Path('scripts/ui/facility_art.gd').write_text('''@tool
extends Control
@export var facility_id := "hq"
var layers: Array = []
func _ready():
 var data = JSON.parse_string(FileAccess.get_file_as_string("res://data/menu_reference.json"))
 for source in data.facilities.get(facility_id, {}).get("layers", []):
  var layer: Dictionary = source.duplicate(); layer.texture = load(layer.src); layers.append(layer)
 resized.connect(queue_redraw); queue_redraw()
func _draw():
 if layers.is_empty(): return
 var bounds := Rect2(); var first := true
 for layer in layers:
  var extent: Vector2 = layer.texture.get_size() * float(layer.scale)
  var rect := Rect2(Vector2(layer.x, layer.y) - extent / 2, extent)
  if first: bounds = rect; first = false
  else: bounds = bounds.merge(rect)
 var zoom := minf(size.x * 0.88 / bounds.size.x, size.y * 0.83 / bounds.size.y)
 for layer in layers:
  var extent: Vector2 = layer.texture.get_size() * float(layer.scale) * zoom
  draw_texture_rect(layer.texture, Rect2(size / 2 + (Vector2(layer.x, layer.y) - bounds.get_center()) * zoom - extent / 2, extent), false)
''',encoding='utf-8')
Path('scripts/ui/facilities_page.gd').write_text('''extends ScrollContainer
const W = preload("res://scripts/ui/menu_widgets.gd")
const Art = preload("res://scripts/ui/facility_art.gd")
const INFO = [["hq", "HQ", "其他设施等级上限 1"], ["factory", "工厂", "单位格纳库 60 格"], ["giantFactory", "巨型工厂", "舰船格纳库 6 格 · 当前无舰船"], ["beacon", "信标", "驾驶员招募未开放"], ["academy", "士官学院", "驾驶员培养未开放"]]
func _ready():
 for i in range(INFO.size()):
  var card = $Cards.get_child(i)
  card.get_node("Column/Actions/Info").pressed.connect(func(): open_info(i, false))
  card.get_node("Column/Actions/Upgrade").pressed.connect(func(): open_info(i, true))
 resized.connect(_layout); _layout()
func _layout(): $Cards.columns = clampi(int(size.x / 235), 1, 4)
func open_info(index: int, upgrade: bool):
 var dialog := AcceptDialog.new(); dialog.title = INFO[index][1] + (" · 升级" if upgrade else " · 信息"); dialog.min_size = Vector2i(400, 400)
 var column := VBoxContainer.new(); dialog.add_child(column)
 var art := Art.new(); art.facility_id = INFO[index][0]; art.custom_minimum_size = Vector2(300, 200); column.add_child(art)
 column.add_child(W.label("当前等级  1 级\\n目标等级  2 级\\n等级上限  5 级\\n升级状态  未开放" if upgrade else "等级  1 级\\n功能  " + INFO[index][2]))
 add_child(dialog); dialog.close_requested.connect(dialog.queue_free); dialog.confirmed.connect(dialog.queue_free); dialog.popup_centered()
''',encoding='utf-8')
# Scene shell and every card are authored, visible in the local scene tree.
s='[gd_scene load_steps=3 format=3]\n[ext_resource type="Script" path="res://scripts/ui/facilities_page.gd" id="1"]\n[ext_resource type="Script" path="res://scripts/ui/facility_art.gd" id="2"]\n'
s+='[node name="Facilities" type="ScrollContainer"]\nsize_flags_vertical = 3\nsize_flags_horizontal = 3\nhorizontal_scroll_mode = 0\nscript = ExtResource("1")\n'
s+='[node name="Cards" type="GridContainer" parent="."]\nlayout_mode = 2\nsize_flags_horizontal = 3\ncolumns = 4\ntheme_override_constants/h_separation = 16\ntheme_override_constants/v_separation = 16\n'
for id,title,desc in [('hq','HQ','其他设施等级上限 1'),('factory','工厂','单位格纳库 60 格'),('giantFactory','巨型工厂','舰船格纳库 6 格 · 当前无舰船'),('beacon','信标','驾驶员招募未开放'),('academy','士官学院','驾驶员培养未开放')]:
 base='Cards/'+id
 s+=f'[node name="{id}" type="PanelContainer" parent="Cards"]\nlayout_mode = 2\nsize_flags_horizontal = 3\ncustom_minimum_size = Vector2(210, 300)\n'
 s+=f'[node name="Column" type="VBoxContainer" parent="{base}"]\nlayout_mode = 2\n'
 s+=f'[node name="Title" type="Label" parent="{base}/Column"]\nlayout_mode = 2\ntext = "{title} · 1 级"\ntheme_override_font_sizes/font_size = 20\n'
 s+=f'[node name="Art" type="Control" parent="{base}/Column"]\nlayout_mode = 2\nsize_flags_vertical = 3\ncustom_minimum_size = Vector2(0, 150)\ntexture_filter = 1\nscript = ExtResource("2")\nfacility_id = "{id}"\n'
 s+=f'[node name="Description" type="Label" parent="{base}/Column"]\nlayout_mode = 2\ntext = "{desc}"\nautowrap_mode = 3\n'
 s+=f'[node name="Actions" type="HBoxContainer" parent="{base}/Column"]\nlayout_mode = 2\n'
 for name,label in [('Info','信息'),('Upgrade','升级')]:s+=f'[node name="{name}" type="Button" parent="{base}/Column/Actions"]\nlayout_mode = 2\ntext = "{label}"\ncustom_minimum_size = Vector2(50, 36)\n'
Path('scenes/main_menu/pages/base/facilities.tscn').write_text(s,encoding='utf-8')
p=Path('scripts/menu_pages.gd');s=p.read_text('utf-8');a=s.index('func facilities(');b=s.index('func inventory(',a)
s=s[:a]+'''func facilities(parent: Control) -> void:
\tparent.add_child(load("res://scenes/main_menu/pages/base/facilities.tscn").instantiate())
'''+s[b:];s=s.replace('{"general":"◇", "raid":"✋", "support":"◎"}','{"general":"✂", "raid":"✊", "support":"✋"}')
p.write_text(s,encoding='utf-8')