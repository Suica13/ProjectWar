from pathlib import Path
r=Path('F:/GodotProject/project-war')
s='''[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://scripts/ui/offline_room.gd" id="1"]
[node name="OfflineRoom" type="VBoxContainer"]
size_flags_horizontal = 3
size_flags_vertical = 3
script = ExtResource("1")
[node name="Title" type="Label" parent="."]
layout_mode = 2
text = "离线演习室 · 新都市 · 0079T1"
theme_override_font_sizes/font_size = 22
[node name="Actions" type="HBoxContainer" parent="."]
layout_mode = 2
[node name="Ready" type="CheckButton" parent="Actions"]
layout_mode = 2
text = "准备"
custom_minimum_size = Vector2(140, 44)
[node name="Start" type="Button" parent="Actions"]
layout_mode = 2
text = "开始战斗"
custom_minimum_size = Vector2(160, 44)
[node name="Formation" type="Button" parent="Actions"]
layout_mode = 2
text = "调整编组"
custom_minimum_size = Vector2(140, 44)
[node name="Summary" type="Label" parent="."]
layout_mode = 2
text = "战力 / 席位"
[node name="Body" type="HBoxContainer" parent="."]
layout_mode = 2
size_flags_vertical = 3
[node name="SettingsScroll" type="ScrollContainer" parent="Body"]
layout_mode = 2
custom_minimum_size = Vector2(330, 0)
horizontal_scroll_mode = 0
[node name="Settings" type="VBoxContainer" parent="Body/SettingsScroll"]
layout_mode = 2
size_flags_horizontal = 3
'''
for name,title in [('TeamA','队伍 A（包含本机玩家）'),('TeamB','队伍 B'),('Duration','战斗时间'),('UnitCost','单位 COST 上限'),('FormationCost','编组 COST 上限')]:
 s+=f'''[node name="{name}Label" type="Label" parent="Body/SettingsScroll/Settings"]
layout_mode = 2
text = "{title}"
[node name="{name}" type="OptionButton" parent="Body/SettingsScroll/Settings"]
layout_mode = 2
custom_minimum_size = Vector2(0, 40)
'''
s+='''[node name="Faction" type="CheckButton" parent="Body/SettingsScroll/Settings"]
layout_mode = 2
text = "阵营限制：联邦 / 吉翁"
custom_minimum_size = Vector2(0, 44)
[node name="Roster" type="Tree" parent="Body"]
layout_mode = 2
size_flags_horizontal = 3
size_flags_vertical = 3
hide_root = true
columns = 3
[node name="Validation" type="Label" parent="."]
layout_mode = 2
autowrap_mode = 3
text = "调整编组后勾选准备"
[node name="Leave" type="Button" parent="."]
layout_mode = 2
size_flags_horizontal = 0
custom_minimum_size = Vector2(160, 40)
text = "解散房间"
'''
(r/'scenes/main_menu/pages/lobby/room.tscn').write_text(s,'utf-8')
p=r/'scripts/menu_pages.gd';s=p.read_text('utf-8');a=s.index('func room(parent: Control)');b=s.index('func formation(',a)
s=s[:a]+'''func room(parent: Control) -> void:
	var panel = load("res://scenes/main_menu/pages/lobby/room.tscn").instantiate(); parent.add_child(panel)
	panel.start_requested.connect(menu.start_battle)
	panel.formation_requested.connect(func(): menu.show_section("base"); menu.show_page("formation"))
	panel.leave_requested.connect(func(): Session.room = {}; menu.show_page("lobby"))

'''+s[b:];p.write_text(s,'utf-8')
p=r/'scripts/session.gd';s=p.read_text('utf-8').replace('and team_count() > 0','and formation_issues().is_empty()')
s+='''
func formation_issues() -> Array:
	var issues: Array = []
	if team_count() == 0: issues.append("至少编入一台机体")
	var total := 0
	for index in range(formation.size()):
		var config: Dictionary = formation[index]
		if not config.enabled: continue
		var cost := loadout_cost(config); total += cost
		if int(room.get("unit_cost_limit", 0)) > 0 and cost > int(room.unit_cost_limit): issues.append("槽 %d 超出单位 COST 上限" % (index + 1))
		if room.get("faction", false) and not "EFSF" in Catalog.index[config.unit].tags: issues.append("槽 %d 不符合队伍 A 的联邦阵营限制" % (index + 1))
	if int(room.get("formation_cost_limit", 0)) > 0 and total > int(room.formation_cost_limit): issues.append("编组总 COST %d 超出房间上限" % total)
	return issues
''';p.write_text(s,'utf-8')
p=r/'scripts/components/battle_ai.gd';s=p.read_text('utf-8').replace('if entry.get("wip", false) or not faction in entry.tags: continue','if entry.get("wip", false) or Session.room.get("faction", false) and not faction in entry.tags: continue');p.write_text(s,'utf-8')