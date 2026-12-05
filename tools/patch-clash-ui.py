from pathlib import Path
p=Path('scripts/components/weapon_controller.gd');s=p.read_text(encoding='utf-8').replace('special_stage.clear()', 'special_stage = {}');p.write_text(s,encoding='utf-8')
p=Path('scripts/components/unit_health.gd');s=p.read_text(encoding='utf-8').replace('if actor.stun_remaining == 0:\n\t\tactor.visual.state_clip = ""','if was_stunned and actor.stun_remaining == 0:\n\t\tactor.visual.state_clip = ""');p.write_text(s,encoding='utf-8')
p=Path('scripts/components/unit_motor.gd');s=p.read_text(encoding='utf-8').replace('actor.visual.guarding = actor.guarding','actor.visual.guarding = actor.guarding or actor.arsenal.counter_stance');p.write_text(s,encoding='utf-8')
p=Path('scenes/battle/pages/battle_hud.tscn');s=p.read_text(encoding='utf-8');s+='''
[node name="Clash" type="PanelContainer" parent="."]
visible = false
anchor_left = 0.5
anchor_right = 0.5
offset_left = -240.0
offset_top = 130.0
offset_right = 240.0
offset_bottom = 250.0
[node name="Column" type="VBoxContainer" parent="Clash"]
layout_mode = 2
[node name="Title" type="Label" parent="Clash/Column"]
layout_mode = 2
horizontal_alignment = 1
text = "格斗压制"
[node name="Progress" type="ProgressBar" parent="Clash/Column"]
layout_mode = 2
custom_minimum_size = Vector2(440, 24)
value = 50.0
show_percentage = false
[node name="Tap" type="Button" parent="Clash/Column"]
layout_mode = 2
custom_minimum_size = Vector2(0, 48)
text = "连续按下开火键"
''';p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_screen.gd');s=p.read_text(encoding='utf-8').replace('\thud.get_node("Abilities/Lock").pressed.connect(_toggle_lock)','\thud.get_node("Abilities/Lock").pressed.connect(_toggle_lock)\n\thud.get_node("Clash/Column/Tap").button_down.connect(func(): fire_input = true)\n\thud.get_node("Clash/Column/Tap").button_up.connect(func(): fire_input = false)')
s=s.replace('\tvar mains: Array = player.model.main_slots','''	var clash_panel: Control = hud.get_node("Clash")
	clash_panel.visible = not player.clash.is_empty() and not deploying
	if clash_panel.visible:
		var record: Dictionary = player.clash.record
		clash_panel.get_node("Column/Title").text = "格斗压制 · %.1fs" % maxf(0, 3 - float(record.elapsed))
		clash_panel.get_node("Column/Progress").value = 50 + 50 * float(record.progress) * int(player.clash.side)
	var mains: Array = player.model.main_slots''',1)
s=s.replace('if event in ["stagger", "daze", "stun", "shieldBreak", "empty"]:', 'if event == "clashWin": hud.get_node("Notice").text = "格斗压制成功"; notice_age = 1.2\n\tif event in ["stagger", "daze", "stun", "shieldBreak", "empty"]:')
p.write_text(s,encoding='utf-8')