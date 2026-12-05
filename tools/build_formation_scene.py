from pathlib import Path
import json
r=Path('.')
def node(n,t,p=None,x=''):return f'\n[node name="{n}" type="{t}"'+(f' parent="{p}"' if p is not None else '')+']\n'+x+'\n'
s='[gd_scene load_steps=3 format=3]\n[ext_resource type="PackedScene" path="res://scenes/main_menu/pages/catalog/unit_browser.tscn" id="1"]\n[ext_resource type="Script" path="res://scripts/ui/unit_preview.gd" id="2"]\n'+node('Formation','VBoxContainer',x='size_flags_horizontal = 3\nsize_flags_vertical = 3')
s+=node('Summary','Label','.','layout_mode = 2\ntext = "编组总费用"\ntheme_override_font_sizes/font_size = 18')+node('Body','HBoxContainer','.','layout_mode = 2\nsize_flags_vertical = 3')+node('Cards','GridContainer','Body','layout_mode = 2\ncolumns = 2\nsize_flags_horizontal = 3\nsize_flags_stretch_ratio = 0.9')
for i in range(4):
 p='Body/Cards/Slot'+str(i)
 s+=node('Slot'+str(i),'PanelContainer','Body/Cards','layout_mode = 2\nsize_flags_horizontal = 3\nsize_flags_vertical = 3')+node('Column','VBoxContainer',p,'layout_mode = 2')
 s+=node('Name','Label',p+'/Column',f'layout_mode = 2\ntext = "出击槽 {i+1}"\ntheme_override_font_sizes/font_size = 18')
 s+=node('Preview','SubViewportContainer',p+'/Column','layout_mode = 2\ncustom_minimum_size = Vector2(170, 120)\nsize_flags_horizontal = 3\nsize_flags_vertical = 3\nscript = ExtResource("2")')
 s+=node('Cost','Label',p+'/Column','layout_mode = 2\ntext = "COST / 再出击"\ntheme_override_font_sizes/font_size = 13')+node('Equipment','Label',p+'/Column','layout_mode = 2\ntext = "装备"\nautowrap_mode = 3\ntheme_override_font_sizes/font_size = 12')
 s+=node('Actions','HBoxContainer',p+'/Column','layout_mode = 2')
 for key,title in [('Select','配属'),('Customize','整备'),('Remove','×')]:s+=node(key,'Button',p+'/Column/Actions','layout_mode = 2\nsize_flags_horizontal = 3\ncustom_minimum_size = Vector2(0, 38)\ntext = '+json.dumps(title,ensure_ascii=False))
s+='\n[node name="UnitBrowser" parent="Body" instance=ExtResource("1")]\nlayout_mode = 2\nsize_flags_horizontal = 3\nsize_flags_stretch_ratio = 1.1\n'
(r/'scenes/main_menu/pages/base/formation.tscn').write_text(s,encoding='utf8')
# Correct full-width shell proportions and add a visible identity field.
p=r/'scripts/menu.gd';s=p.read_text(encoding='utf8').replace('ui_theme.default_font_size = 18','ui_theme.default_font_size = 14').replace('Vector2(208, 0)','Vector2(140, 0)').replace('12 if narrow else 24','6 if narrow else 8')
s=s.replace('brand.add_theme_font_size_override("font_size", 20 if narrow else 26)','brand.add_theme_font_size_override("font_size", 18 if narrow else 22)')
s=s.replace('\tsettings_button.pressed.connect(func(): show_section("settings"))','\tsettings_button.pressed.connect(open_settings)\n\tvar identity = find_child("PilotName", true, false)\n\tidentity.text = Session.pilot_name\n\tidentity.text_changed.connect(func(value): Session.pilot_name = value; Session.save_profile())')
s=s.replace('\touter.hide()','\touter.hide()\n\tGameAudio.play_music("battle")').replace('\t\touter.show()','\t\touter.show()\n\t\tGameAudio.stop_battle()')
s+='''
func open_settings() -> void:
	var panel = load("res://scenes/shared/settings.tscn").instantiate()
	panel.theme = theme
	add_child(panel)
'''
p.write_text(s,encoding='utf8')