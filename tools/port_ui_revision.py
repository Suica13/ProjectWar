from pathlib import Path
r=Path(__file__).resolve().parent.parent
def node(name,typ,parent='.',props=''):
 return f'\n[node name="{name}" type="{typ}" parent="{parent}"]\nlayout_mode = 2\n'+props+'\n'
s='[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://scripts/deployment_map.gd" id="1"]\n[node name="Deployment" type="PanelContainer"]\nanchors_preset = 15\nanchor_right = 1.0\nanchor_bottom = 1.0\noffset_left = 24.0\noffset_top = 24.0\noffset_right = -24.0\noffset_bottom = -24.0\n'
s+=node('Column','VBoxContainer')+node('Title','Label','Column','text = "选择出击地点 · 新都市"\ntheme_override_font_sizes/font_size = 24')
s+=node('Countdown','Label','Column','text = "请选择机体与己方基地"')+node('Body','HBoxContainer','Column','size_flags_vertical = 3')
s+=node('Map','Control','Column/Body','size_flags_horizontal = 3\nsize_flags_vertical = 3\ncustom_minimum_size = Vector2(280, 200)\nscript = ExtResource("1")')
s+=node('Choices','VBoxContainer','Column/Body','custom_minimum_size = Vector2(300, 0)\nsize_flags_horizontal = 3')+node('Caption','Label','Column/Body/Choices','text = "可选单位（4）"')
for i in range(4):s+=node('Slot'+str(i),'Button','Column/Body/Choices',f'text = "{i+1} · RGM-79 吉姆"\ncustom_minimum_size = Vector2(0, 58)\ntoggle_mode = true')
s+=node('Spawn','OptionButton','Column/Body/Choices','custom_minimum_size = Vector2(0, 48)')+node('Confirm','Button','Column','text = "确认出击"\ncustom_minimum_size = Vector2(0, 52)')
(r/'scenes/battle/pages/deployment.tscn').write_text(s,encoding='utf8')
s='[gd_scene format=3]\n[node name="Formation" type="GridContainer"]\ncolumns = 2\nsize_flags_horizontal = 3\n'
for i in range(4):
 p='Slot'+str(i);s+=node(p,'PanelContainer',props='size_flags_horizontal = 3')+node('Column','VBoxContainer',p)
 s+=node('Name','Label',p+'/Column',f'text = "出击槽 {i+1} · RGM-79 吉姆"\ntheme_override_font_sizes/font_size = 22')
 s+=node('Weapon','Label',p+'/Column','text = "光束喷枪 / 光束军刀 / 头部火神炮"\nautowrap_mode = 3')
 s+=node('Enabled','CheckButton',p+'/Column','text = "编入出击"\ncustom_minimum_size = Vector2(0, 52)')+node('Customize','Button',p+'/Column','text = "客制化装备"\ncustom_minimum_size = Vector2(0, 52)')
(r/'scenes/main_menu/pages/base/formation.tscn').write_text(s,encoding='utf8')
p=r/'scripts/menu_pages.gd';s=p.read_text(encoding='utf8');a=s.index('\tfor index in range(4):',s.index('func formation('));b=s.index('\t_save_label(parent)',a)
s=s[:a]+'''	var grid = load("res://scenes/main_menu/pages/base/formation.tscn").instantiate()
	parent.add_child(grid)
	for index in range(4):
		var config: Dictionary = Session.formation[index]
		var column = grid.get_node("Slot%d/Column" % index)
		column.get_node("Weapon").text = Session.weapon(Session.PRIMARY_IDS[config.primary]).name + " / 光束军刀 / 火神炮"
		var enabled = column.get_node("Enabled")
		enabled.button_pressed = config.enabled
		enabled.toggled.connect(func(value):
			Session.formation[index].enabled = value
			_save())
		column.get_node("Customize").pressed.connect(func():
			custom_slot = index
			menu.show_page("customize"))
'''+s[b:];p.write_text(s,encoding='utf8')