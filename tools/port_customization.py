from pathlib import Path
r=Path('.')
def node(name,typ,props=''):
 return f'\n[node name="{name}" type="{typ}" parent="."]\nlayout_mode = 2\n'+props+'\n'
s='[gd_scene format=3]\n[node name="Customization" type="VBoxContainer"]\nsize_flags_horizontal = 3\n'
for name,title in [('Slot','选择出击编组槽位'),('Primary','主武器')]:
 s+=node(name+'Label','Label',f'text = "{title}"')+node(name,'OptionButton','custom_minimum_size = Vector2(0, 52)')
s+=node('Preview','VBoxContainer')+node('Stats','Label','text = "RGM-79 吉姆"\nautowrap_mode = 3')
s+=node('FixedWeapons','Label','text = "固定装备：光束军刀 / 头部火神炮"')+node('Shield','CheckButton','text = "装备联邦标准盾 · 8000 耐久"\ncustom_minimum_size = Vector2(0, 52)')
s+=node('SaveState','Label','text = "配置自动保存在本机"')+node('Back','Button','text = "返回编组"\ncustom_minimum_size = Vector2(0, 52)')
(r/'scenes/main_menu/pages/base/customization.tscn').write_text(s,encoding='utf8')
p=r/'scripts/menu_pages.gd';s=p.read_text(encoding='utf8');a=s.index('func customize(');b=s.index('\nfunc _save()',a)
s=s[:a]+'''func customize(parent: Control) -> void:
	var panel = load("res://scenes/main_menu/pages/base/customization.tscn").instantiate()
	parent.add_child(panel)
	var slot = panel.get_node("Slot")
	for index in range(4):
		slot.add_item("出击槽 %d" % (index + 1))
	slot.select(custom_slot)
	slot.item_selected.connect(func(index):
		custom_slot = index
		show_page("customize"))
	var config: Dictionary = Session.formation[custom_slot]
	preview(panel.get_node("Preview"), config.primary, config.shield)
	var stats: Dictionary = Session.stats(config)
	panel.get_node("Stats").text = "RGM-79 吉姆 · COST %d · 再出击 %ds\\nHP %d / EN %d / 盾 %d" % [Session.loadout_cost(config), Session.loadout_cost(config) / 5, stats.hp, stats.en, stats.shield]
	var primary = panel.get_node("Primary")
	for id in Session.PRIMARY_IDS:
		primary.add_item(Session.weapon(id).name)
	primary.select(config.primary)
	primary.item_selected.connect(func(index):
		Session.formation[custom_slot].primary = index
		_save()
		show_page("customize"))
	panel.get_node("Shield").button_pressed = config.shield
	panel.get_node("Shield").toggled.connect(func(value):
		Session.formation[custom_slot].shield = value
		_save()
		show_page("customize"))
	panel.get_node("Back").pressed.connect(func(): menu.show_page("formation"))
	panel.get_node("SaveState").text = "配置自动保存在本机" if Session.save_error.is_empty() else Session.save_error
''' +s[b:];p.write_text(s,encoding='utf8')