from pathlib import Path
out=['[gd_scene format=3]']
def node(name,typ,parent=None,props=''):
 out.append(f'[node name="{name}" type="{typ}"'+(f' parent="{parent}"' if parent is not None else '')+']\n'+props)
full='anchors_preset = 15\nanchor_right = 1.0\nanchor_bottom = 1.0\nmouse_filter = 2'
node('HUD','Control',props=full)
node('PauseButton','Button','.', 'offset_left = 16.0\noffset_top = 16.0\noffset_right = 104.0\noffset_bottom = 56.0\ntext = "设置"')
node('MapButton','Button','.', 'offset_left = 112.0\noffset_top = 16.0\noffset_right = 204.0\noffset_bottom = 56.0\ntext = "地图 [M]"')
node('Status','Label','.', 'offset_left = 20.0\noffset_top = 62.0\noffset_right = 370.0\noffset_bottom = 90.0\ntext = "新都市"\ntheme_override_font_sizes/font_size = 13\nmouse_filter = 2')
node('Gauge','Label','.', 'anchor_left = 0.5\nanchor_right = 0.5\noffset_left = -220.0\noffset_top = 12.0\noffset_right = 220.0\noffset_bottom = 42.0\nhorizontal_alignment = 1\ntext = "10:00"\ntheme_override_font_sizes/font_size = 24\nmouse_filter = 2')
for name,y,color in [('TeamA',47,'0.1, 0.65, 0.95, 1'),('TeamB',69,'0.85, 0.24, 0.22, 1')]:
 node(name,'ProgressBar','.',f'anchor_left = 0.5\nanchor_right = 0.5\noffset_left = -210.0\noffset_right = 210.0\noffset_top = {y}.0\noffset_bottom = {y+18}.0\nvalue = 100.0\nshow_percentage = false\nmodulate = Color({color})\nmouse_filter = 2')
 node(name+'Text','Label',name,full+'\nhorizontal_alignment = 1\ntext = "队伍"\ntheme_override_font_sizes/font_size = 12')
node('Vitals','VBoxContainer','.', 'anchor_top = 1.0\nanchor_bottom = 1.0\noffset_left = 20.0\noffset_top = -132.0\noffset_right = 300.0\noffset_bottom = -18.0\nmouse_filter = 2')
for name in ['HP','EN','Shield','DP','Boost']:
 node(name,'ProgressBar','Vitals','layout_mode = 2\ncustom_minimum_size = Vector2(0, 18)\nvalue = 100.0\nshow_percentage = false\nmouse_filter = 2')
 node(name+'Text','Label','Vitals/'+name,full+'\nhorizontal_alignment = 1\ntext = "'+name+'"\ntheme_override_font_sizes/font_size = 12')
node('WeaponBar','HBoxContainer','.', 'anchor_left = 1.0\nanchor_top = 1.0\nanchor_right = 1.0\nanchor_bottom = 1.0\noffset_left = -620.0\noffset_top = -76.0\noffset_right = -20.0\noffset_bottom = -18.0\ntheme_override_constants/separation = 6')
for i in range(5):
 node('Weapon'+str(i),'Button','WeaponBar',f'layout_mode = 2\ncustom_minimum_size = Vector2(142, 58)\ntoggle_mode = true\ntext = "{i+1} 武器"\ntheme_override_font_sizes/font_size = 13')
node('Secondary','Button','WeaponBar','layout_mode = 2\ncustom_minimum_size = Vector2(142, 58)\ntext = "Q 副武器"\ntheme_override_font_sizes/font_size = 13')
node('Feed','Label','.', 'anchor_left = 1.0\nanchor_right = 1.0\noffset_left = -340.0\noffset_top = 210.0\noffset_right = -20.0\noffset_bottom = 330.0\nhorizontal_alignment = 2\ntheme_override_font_sizes/font_size = 13\nmouse_filter = 2')
node('Notice','Label','.', 'anchor_left = 0.5\nanchor_top = 0.5\nanchor_right = 0.5\nanchor_bottom = 0.5\noffset_left = -300.0\noffset_top = -110.0\noffset_right = 300.0\noffset_bottom = -60.0\nhorizontal_alignment = 1\ntheme_override_font_sizes/font_size = 32\nmouse_filter = 2')
node('MessagePanel','PanelContainer','.', 'visible = false\nanchor_left = 0.5\nanchor_top = 0.5\nanchor_right = 0.5\nanchor_bottom = 0.5\noffset_left = -240.0\noffset_top = -180.0\noffset_right = 240.0\noffset_bottom = 180.0')
node('Column','VBoxContainer','MessagePanel','layout_mode = 2')
node('MessageText','Label','MessagePanel/Column','layout_mode = 2\ncustom_minimum_size = Vector2(440, 160)\nhorizontal_alignment = 1\nautowrap_mode = 3')
for name,text in [('ResumeButton','继续战斗'),('SettingsButton','画面 / 声音 / 操作设置'),('LeaveButton','返回离线房间')]:
 node(name,'Button','MessagePanel/Column','layout_mode = 2\ncustom_minimum_size = Vector2(0, 48)\ntext = "'+text+'"')
Path('scenes/battle/pages/battle_hud.tscn').write_text('\n\n'.join(out)+'\n',encoding='utf-8')