from pathlib import Path
p=Path('scripts/session.gd');s=p.read_text(encoding='utf-8').replace('config[key] = item[key]','config[key] = item[key].map(func(value): return int(value))').replace('"touch": "auto"','"touch": "auto", "fps": 60');p.write_text(s,encoding='utf-8')
p=Path('scripts/ui/settings_panel.gd');s=p.read_text(encoding='utf-8').replace('fps.select(1)','fps.select([30, 60, 120, 0].find(int(Session.settings.fps)))').replace('Engine.max_fps = [30, 60, 120, 0][index]','Session.set_setting("fps", [30, 60, 120, 0][index])');p.write_text(s,encoding='utf-8')
p=Path('scripts/core/game_audio.gd');s=p.read_text(encoding='utf-8').replace('func apply_settings() -> void:','func apply_settings() -> void:\n\tEngine.max_fps = int(Session.settings.fps)');p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_screen.gd');s=p.read_text(encoding='utf-8').replace('bar.modulate = Color','bar.self_modulate = Color').replace('var secondary_input := false','var secondary_input := false\nvar system_input := false\nvar flight_input := false\nvar transform_input := false')
s=s.replace('\thud.get_node("MapButton").pressed.connect(_toggle_map)','''	hud.get_node("MapButton").pressed.connect(_toggle_map)
	for pair in [["System", "system"], ["Flight", "flight"], ["Transform", "transform"]]:
		var button: Button = hud.get_node("Abilities/" + str(pair[0]))
		button.button_down.connect(func(): set(str(pair[1]) + "_input", true))
		button.button_up.connect(func(): set(str(pair[1]) + "_input", false))
	hud.get_node("Abilities/Lock").pressed.connect(_toggle_lock)
	Session.settings_changed.connect(_apply_settings)
	_apply_settings()''')
s=s.replace('"system": Input.is_physical_key_pressed(KEY_F), "flight": Input.is_physical_key_pressed(KEY_G), "transform": Input.is_physical_key_pressed(KEY_T)','"system": system_input or Input.is_physical_key_pressed(KEY_F), "flight": flight_input or Input.is_physical_key_pressed(KEY_G), "transform": transform_input or Input.is_physical_key_pressed(KEY_T)')
s=s.replace('\tvar player = world.player\n\tstatus.text','''	var player = world.player
	hud.get_node("Abilities/System").visible = not player.abilities.find_type(["overdrive", "overboost", "fullboost"]).is_empty()
	hud.get_node("Abilities/Flight").visible = not player.abilities.find_type(["flight"]).is_empty()
	hud.get_node("Abilities/Transform").visible = not player.abilities.find_type(["transform"]).is_empty()
	hud.get_node("Abilities").visible = not deploying
	status.text''',1)
s+='''
func _apply_settings() -> void:
	touch_mode = Session.settings.touch == "on" or Session.settings.touch == "auto" and OS.has_feature("android")
	_layout()
'''
p.write_text(s,encoding='utf-8')
p=Path('scenes/battle/pages/battle_hud.tscn');s=p.read_text(encoding='utf-8').replace('modulate = Color','self_modulate = Color');s+='''
[node name="Abilities" type="HBoxContainer" parent="."]
offset_left = 20.0
offset_top = 94.0
offset_right = 400.0
offset_bottom = 134.0
'''
for name,label in [('System','F 系统'),('Flight','G 飞行'),('Transform','T 变形'),('Lock','锁定')]:s+=f'\n[node name="{name}" type="Button" parent="Abilities"]\nlayout_mode = 2\ncustom_minimum_size = Vector2(80, 40)\ntext = "{label}"\n'
p.write_text(s,encoding='utf-8')
p=Path('export_presets.cfg');s=p.read_text(encoding='utf-8').replace('include_filter="data/*.json"','include_filter="data/*.json,data/units/*.json"');p.write_text(s,encoding='utf-8')