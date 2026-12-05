from pathlib import Path
p=Path('scripts/battle_screen.gd');s=p.read_text(encoding='utf-8').replace('var lock_target = null','var lock_target = null\nvar scoped := false\nvar scope_pan := Vector2.ZERO')
s=s.replace('\timpact = maxf(0, impact - delta * 1.7)','''	impact = maxf(0, impact - delta * 1.7)
	var weapon: Dictionary = world.player.weapon_data()
	if weapon.get("category", "") != "sniper" and not str(weapon.get("template", "")).begins_with("sniper_"): scoped = false
	var aim_offset := (get_viewport().get_mouse_position() - get_viewport_rect().size / 2) / world.camera.zoom
	scope_pan = scope_pan.lerp(aim_offset * 0.8 if scoped else Vector2.ZERO, minf(1, delta * 7))''',1)
s=s.replace('else: world.camera.offset = Vector2.ZERO','else: world.camera.offset = Vector2.ZERO\n\tworld.camera.offset += scope_pan',1)
s=s.replace('func _toggle_lock() -> void:\n','''func _toggle_lock() -> void:
	var weapon: Dictionary = world.player.weapon_data()
	if weapon.get("category", "") == "sniper" or str(weapon.get("template", "")).begins_with("sniper_"):
		scoped = not scoped; return
''',1)
s=s.replace('\t\t\tlock_target = candidate','\t\t\tlock_target = candidate\n\tif lock_target != null: GameAudio.play_at(Catalog.audio.get("lock"), world.player.position, world.player.position)',1)
s=s.replace('\tvar font := get_theme_default_font()','''	var font := get_theme_default_font()
	if scoped:
		var center_scope := get_viewport().get_mouse_position()
		var radius := get_viewport_rect().size.y * 0.213
		for segment in range(64):
			var first := TAU * segment / 64; var second := TAU * (segment + 1) / 64
			var a := Vector2.from_angle(first); var b := Vector2.from_angle(second)
			hud.draw_colored_polygon(PackedVector2Array([center_scope + a * radius, center_scope + a * 4000, center_scope + b * 4000, center_scope + b * radius]), Color(0, 0, 0, 0.81))
		hud.draw_arc(center_scope, radius, 0, TAU, 64, Color("b5caca"), 2)''',1)
p.write_text(s,encoding='utf-8')
p=Path('scenes/main_menu/pages/base/customization.tscn');s='''[gd_scene load_steps=2 format=3]
[ext_resource type="Script" path="res://scripts/ui/unit_preview.gd" id="1"]
[node name="Customization" type="VBoxContainer"]
size_flags_vertical = 3
[node name="Title" type="Label" parent="."]
layout_mode = 2
theme_override_font_sizes/font_size = 22
text = "整备"
[node name="Body" type="HBoxContainer" parent="."]
layout_mode = 2
size_flags_vertical = 3
[node name="Model" type="VBoxContainer" parent="Body"]
layout_mode = 2
size_flags_horizontal = 3
[node name="Preview" type="SubViewportContainer" parent="Body/Model"]
layout_mode = 2
size_flags_horizontal = 3
size_flags_vertical = 3
custom_minimum_size = Vector2(260, 220)
script = ExtResource("1")
[node name="Stats" type="Label" parent="Body/Model"]
layout_mode = 2
autowrap_mode = 3
[node name="Attributes" type="Label" parent="Body/Model"]
layout_mode = 2
autowrap_mode = 3
[node name="Scroll" type="ScrollContainer" parent="Body"]
layout_mode = 2
size_flags_horizontal = 3
horizontal_scroll_mode = 0
[node name="Equipment" type="VBoxContainer" parent="Body/Scroll"]
layout_mode = 2
size_flags_horizontal = 3
[node name="Back" type="Button" parent="."]
layout_mode = 2
custom_minimum_size = Vector2(0, 42)
text = "返回编组"
''';p.write_text(s,encoding='utf-8')
p=Path('scripts/menu_pages.gd');s=p.read_text(encoding='utf-8');a=s.index('func customize(');b=s.index('func _weapon_picker(',a)
s=s[:a]+'''func customize(parent: Control) -> void:
	var panel = load("res://scenes/main_menu/pages/base/customization.tscn").instantiate(); parent.add_child(panel)
	var column: VBoxContainer = panel.get_node("Body/Scroll/Equipment")
	var config: Dictionary = Session.formation[custom_slot]
	var data: Dictionary = Session.model(config)
	panel.get_node("Title").text = "整备 · " + data.unit.name + "  /  出击槽 %d" % (custom_slot + 1)
	panel.get_node("Body/Model/Preview").configure(config)
	var stats: Dictionary = Session.stats(config)
	panel.get_node("Body/Model/Stats").text = "COST %d · 再出击 %ds\\nHP %d / EN %d / 盾 %d\\n移动 %.0f · 推进 %.0f" % [Session.loadout_cost(config), Session.loadout_cost(config)/5, stats.hp, stats.en, stats.shield, stats.speed, stats.boost]
	var defenses: Dictionary = data.unit.get("defenses", {})
	var lines: Array = []
	for pair in [["shell", "实弹"], ["beam", "光束"], ["melee", "格斗"], ["dp", "DP"]]:
		var defense: Dictionary = defenses.get(pair[0], {})
		lines.append("%s抗性  %.1f%% + %.1f" % [pair[1], defense.get("percent", 0), defense.get("flat", 0)])
	panel.get_node("Body/Model/Attributes").text = "\\n".join(lines)
	var kits: Array = Catalog.index[config.unit].kits
	var selected := 0
	for index in range(kits.size()):
		if kits[index].id == config.kit: selected = index
	select(column, "装备套件", kits.map(func(item): return item.name), selected, func(index):
		Session.formation[custom_slot].kit = kits[index].id
		Session.formation[custom_slot].erase("main_slots"); Session.formation[custom_slot].erase("secondary_slots")
		_save(); show_page("customize"))
	for place in range(mini(5, data.main_slots.size())): _weapon_picker(column, data, int(data.main_slots[place]), place, false)
	for place in range(data.secondary_slots.size()): _weapon_picker(column, data, int(data.secondary_slots[place]), place, true)
	var shield := CheckButton.new(); shield.text = "装备盾牌"; shield.button_pressed = config.shield; shield.disabled = not data.unit.has("shield"); column.add_child(shield)
	shield.toggled.connect(func(value): Session.formation[custom_slot].shield = value; _save(); show_page("customize"))
	column.add_child(label("单位特性", 18))
	for ability in data.unit.get("abilities", []): column.add_child(label(str(ability.name) + "\\n" + str(ability.get("description", "")), 13))
	panel.get_node("Back").pressed.connect(func(): menu.show_page("formation"))

'''+s[b:];p.write_text(s,encoding='utf-8')