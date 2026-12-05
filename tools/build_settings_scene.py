from pathlib import Path
import json
r=Path('.')
def node(n,t,p=None,x=''):return f'\n[node name="{n}" type="{t}"'+(f' parent="{p}"' if p is not None else '')+']\n'+x+'\n'
s='[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://scripts/ui/settings_panel.gd" id="1"]\n'+node('Settings','Control',x='layout_mode = 3\nanchors_preset = 15\nanchor_right = 1.0\nanchor_bottom = 1.0\nscript = ExtResource("1")')
s+=node('Dim','ColorRect','.','layout_mode = 1\nanchors_preset = 15\nanchor_right = 1.0\nanchor_bottom = 1.0\ncolor = Color(0, 0, 0, 0.65)')
s+=node('Panel','PanelContainer','.','layout_mode = 1\nanchor_left = 0.12\nanchor_top = 0.1\nanchor_right = 0.88\nanchor_bottom = 0.9')+node('Column','VBoxContainer','Panel','layout_mode = 2')
s+=node('Heading','HBoxContainer','Panel/Column','layout_mode = 2')+node('Title','Label','Panel/Column/Heading','layout_mode = 2\nsize_flags_horizontal = 3\ntext = "设置"\ntheme_override_font_sizes/font_size = 24')+node('Close','Button','Panel/Column/Heading','layout_mode = 2\ntext = "关闭"\ncustom_minimum_size = Vector2(80, 44)')
s+=node('Tabs','TabContainer','Panel/Column','layout_mode = 2\nsize_flags_vertical = 3')
for tab in ['Visual','Sound','Controls','Language','Debug']:s+=node(tab,'VBoxContainer','Panel/Column/Tabs','layout_mode = 2\ntheme_override_constants/separation = 12')
base='Panel/Column/Tabs/'
for name,title in [('Quality','画面等级'),('FPS','帧率上限')]:s+=node(name+'Label','Label',base+'Visual','layout_mode = 2\ntext = '+json.dumps(title,ensure_ascii=False))+node(name,'OptionButton',base+'Visual','layout_mode = 2\ncustom_minimum_size = Vector2(0, 40)')
for name,title in [('shadows','动态阴影'),('particles','粒子特效'),('limitWorldPixels','降低高分屏战场分辨率'),('Fullscreen','全屏')]:s+=node(name,'CheckButton',base+'Visual','layout_mode = 2\ntext = '+json.dumps(title,ensure_ascii=False)+'\ncustom_minimum_size = Vector2(0, 40)')
for name,title in [('master','主音量'),('music','音乐'),('sfx','战斗音效'),('footsteps','脚步与着陆'),('propulsion','推进器')]:
 s+=node(name+'Row','HBoxContainer',base+'Sound','layout_mode = 2')+node('Label','Label',base+'Sound/'+name+'Row','layout_mode = 2\ncustom_minimum_size = Vector2(140, 0)\ntext = '+json.dumps(title,ensure_ascii=False))+node(name,'HSlider',base+'Sound/'+name+'Row','layout_mode = 2\nsize_flags_horizontal = 3\nmax_value = 1.0\nstep = 0.01\nvalue = 1.0\ncustom_minimum_size = Vector2(200, 36)')+node('Value','Label',base+'Sound/'+name+'Row','layout_mode = 2\ncustom_minimum_size = Vector2(60, 0)\ntext = "100%"')
s+=node('Track','OptionButton',base+'Sound','layout_mode = 2\ncustom_minimum_size = Vector2(0, 40)')
s+=node('Keys','Label',base+'Controls','layout_mode = 2\ntext = "WASD 移动 · Shift 推进 · 空格防御\\n鼠标左键攻击 · 右键锁定 / 瞄准镜\\n1–5 主武器 · Q 副武器 · R 换弹 · M 战术地图\\nF 系统 · G 飞行 · Esc 设置"\nautowrap_mode = 3')
s+=node('Touch','OptionButton',base+'Controls','layout_mode = 2\ncustom_minimum_size = Vector2(0, 40)')+node('rotationLock','CheckButton',base+'Controls','layout_mode = 2\ntext = "锁定横屏方向"\ncustom_minimum_size = Vector2(0, 40)')
for name,title in [('Export','导出存档'),('Import','导入存档')]:s+=node(name,'Button',base+'Controls','layout_mode = 2\ntext = '+json.dumps(title,ensure_ascii=False)+'\ncustom_minimum_size = Vector2(0, 42)')
s+=node('StorageStatus','Label',base+'Controls','layout_mode = 2\ntext = "编组、装备与设置保存在本机"\nautowrap_mode = 3')
s+=node('Locale','OptionButton',base+'Language','layout_mode = 2\ncustom_minimum_size = Vector2(0, 44)')
for name,title in [('performanceStats','性能统计'),('debug','显示碰撞判定')]:s+=node(name,'CheckButton',base+'Debug','layout_mode = 2\ntext = '+json.dumps(title,ensure_ascii=False)+'\ncustom_minimum_size = Vector2(0, 44)')
s+=node('Info','Label',base+'Debug','layout_mode = 2\ntext = "Godot · 离线战斗\\n167 单位 / 0079T1"')
s+=node('Files','FileDialog','.','access = 2\nfilters = PackedStringArray("*.json ; ProjectWar 存档")')
(r/'scenes/shared/settings.tscn').write_text(s,encoding='utf8')