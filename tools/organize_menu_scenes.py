from pathlib import Path
p=Path('scripts/ui/menu_widgets.gd');s=p.read_text('utf-8')
s=s.replace('var tag = label(badge, 16); tag.size_flags_horizontal = Control.SIZE_SHRINK_END; tag.mouse_filter = Control.MOUSE_FILTER_IGNORE; row.add_child(tag)', '''var tag = label(badge, 12); tag.autowrap_mode = TextServer.AUTOWRAP_OFF; tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
 tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
 if badge in ["1", "2", "3", "4", "5", "Q", "盾牌"]:
  tag.size_flags_horizontal = Control.SIZE_SHRINK_END; row.add_child(tag)
 else:
  col.add_child(tag); node.custom_minimum_size.y = 90''')
p.write_text(s,encoding='utf-8')
p=Path('scenes/main_menu/pages/base/customization.tscn');s=p.read_text('utf-8').replace('[node name="Choices" type="VBoxContainer"','[node name="Choices" type="GridContainer"');s+='columns = 2\n';p.write_text(s,encoding='utf-8')
p=Path('scripts/ui/customization_page.gd');s=p.read_text('utf-8').replace('var title := str(d.get("name", "未装备盾牌"))','var title := ("盾牌" if not d.is_empty() else "未装备盾牌") if entry.kind == "shield" else str(d.get("name", ""))')
s=s.replace('str(d.get("name", "未装备盾牌")), 20','("盾牌" if not d.is_empty() else "未装备盾牌") if entry.kind == "shield" else str(d.get("name", "")), 20')
s=s.replace('str(shield.get("name", "不装备盾牌"))','"盾牌" if not id.is_empty() else "不装备盾牌"')
s=s.replace('W.stat(grid, "绑定装备", "缺少绑定装备" if w.get("binding_unavailable", false) else "无" if not w.get("shieldLocked", false) else "盾牌 / 绑定武器")','W.stat(grid, "绑定装备", Stats.menu_data().units[config.unit].get("bindings", {}).get(w.id, "无"))')
p.write_text(s,encoding='utf-8')
p=Path('tools/import-menu-reference.mjs');s=p.read_text('utf-8').replace("import {tagLabel}","import {bindingLabel} from 'file:///F:/ProjectWar/public/equipment-bindings.js';\nimport {tagLabel}")
s=s.replace('parts:m.unit.parts||[]','parts:m.unit.parts||[],bindings:Object.fromEntries(Object.entries(m.loadoutLibrary||{}).map(([key,v])=>[v.weapon.id,bindingLabel(m,key)]))')
s=s.replace('JSON.stringify({reference:compact', 'JSON.stringify({maxima:{hp:Math.max(...[raw,...Object.values(raw.roster)].map(d=>d.unit.stats.hp)),en:Math.max(...[raw,...Object.values(raw.roster)].map(d=>d.unit.stats.en))},reference:compact')
p.write_text(s,encoding='utf-8')
p=Path('scripts/ui/unit_statistics.gd');s=p.read_text('utf-8').replace('u.stats.hp, 100000','u.stats.hp, menu_data().maxima.hp').replace('u.stats.en, 3000','u.stats.en, menu_data().maxima.en');p.write_text(s,encoding='utf-8')
Path('scripts/ui/role_badge.gd').write_text('''@tool
extends Control
@export var role := "general":
 set(value): role = value; queue_redraw()
func _ready(): custom_minimum_size = Vector2(26, 26)
func _draw():
 var styles := {"general": ["✂︎", "76baff", "173e67"], "support": ["✋︎", "91efb3", "1c503a"], "raid": ["✊︎", "ff9298", "5d2935"], "normal": ["●", "c7d2dc", "344451"]}
 var spec: Array = styles.get(role, styles.normal)
 draw_rect(Rect2(Vector2.ZERO, Vector2(26, 26)), Color(spec[2])); draw_rect(Rect2(Vector2.ONE, Vector2(24, 24)), Color(spec[1]), false)
 var font := SystemFont.new(); font.font_names = PackedStringArray(["Segoe UI Symbol", "Noto Sans Symbols 2"])
 if role == "general": draw_set_transform(Vector2(13, 13), -PI / 4); draw_string(font, Vector2(-10, 7), spec[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(spec[1]))
 else: draw_string(font, Vector2(3, 20), spec[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(spec[1]))
''',encoding='utf-8')
p=Path('scenes/main_menu/pages/base/formation.tscn');s=p.read_text('utf-8').replace('load_steps=4','load_steps=5').replace('[node name="Formation"','[ext_resource type="Script" path="res://scripts/ui/role_badge.gd" id="4"]\n\n[node name="Formation"');s=s.replace('name="Role" type="Label"','name="Role" type="Control"').replace('text = "◇"\ntheme_override_font_sizes/font_size = 19','script = ExtResource("4")\ncustom_minimum_size = Vector2(26, 26)');p.write_text(s,encoding='utf-8')
p=Path('scripts/menu_pages.gd');s=p.read_text('utf-8').replace('column.get_node("Heading/Role").text = {"general":"✂", "raid":"✊", "support":"✋"}.get(data.unit.get("combatRole", "general"), "◇")','column.get_node("Heading/Role").role = data.unit.get("combatRole", "general")');p.write_text(s,encoding='utf-8')
p=Path('scripts/menu.gd');s=p.read_text('utf-8').replace('_style("1b242e", "5b7184")','_style("102733", "426779")').replace('_style("19242f", "3b4f60")','_style("203945", "4c7183")');p.write_text(s,encoding='utf-8')
# Explicitly checked, workspace-contained scene relocation.
root=Path('.').resolve()
mapping={
'menu.tscn':'main_menu/menu.tscn',
'formation.tscn':'main_menu/pages/base/formation.tscn',
'customization.tscn':'main_menu/pages/base/customization.tscn',
'facilities.tscn':'main_menu/pages/base/facilities.tscn',
'room.tscn':'main_menu/pages/lobby/room.tscn',
'unit_browser.tscn':'main_menu/pages/catalog/unit_browser.tscn',
'unit_row.tscn':'main_menu/components/unit_row.tscn',
'settings.tscn':'shared/settings.tscn',
'battle_screen.tscn':'battle/battle_screen.tscn',
'battle_hud.tscn':'battle/pages/battle_hud.tscn',
'deployment.tscn':'battle/pages/deployment.tscn',
'tactical_map.tscn':'battle/pages/tactical_map.tscn'}
for old,new in mapping.items():
 src=(root/'scenes'/old).resolve();dst=(root/'scenes'/new).resolve()
 assert src.is_relative_to(root/'scenes') and dst.is_relative_to(root/'scenes')
 if src.exists():
  assert not dst.exists(),str(dst)
  dst.parent.mkdir(parents=True,exist_ok=True);src.rename(dst)
for base in ['scripts','scenes','tests','tools','docs']:
 for p in (root/base).rglob('*'):
  if not p.is_file() or p.suffix not in ['.gd','.tscn','.md','.py','.mjs','.js','.ps1']:continue
  s=p.read_text('utf-8');original=s
  for old,new in mapping.items():s=s.replace('scenes/'+old,'scenes/'+new)
  if s!=original:p.write_text(s,encoding='utf-8')
for filename in ['project.godot','README.md']:
 p=root/filename;s=p.read_text('utf-8')
 for old,new in mapping.items():s=s.replace('scenes/'+old,'scenes/'+new)
 p.write_text(s,encoding='utf-8')