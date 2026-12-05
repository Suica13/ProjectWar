from pathlib import Path
p=Path('scenes/battle/pages/deployment.tscn');s=p.read_text(encoding='utf-8').replace('custom_minimum_size = Vector2(0, 46)','custom_minimum_size = Vector2(0, 112)\nsize_flags_horizontal = 3\nclip_text = true');p.write_text(s,encoding='utf-8')
p=Path('tests/capture.gd');s=p.read_text(encoding='utf-8').replace('\tawait capture("lobby")','''	await capture("lobby")
	menu.open_settings()
	var settings = menu.get_child(menu.get_child_count() - 1)
	await capture("settings")
	settings.get_node("Panel/Column/Tabs").current_tab = 1
	await capture("settings-audio")
	settings.queue_free(); await process_frame''',1)
s=s.replace('\tawait capture("battle-50v50")','\tawait capture("battle-50v50")\n\tmenu.battle_screen._toggle_map(); await capture("tactical-map"); menu.battle_screen._toggle_map()',1);p.write_text(s,encoding='utf-8')