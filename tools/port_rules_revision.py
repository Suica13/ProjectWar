from pathlib import Path
r=Path('.')
def edit(p,f):
 p=r/p;p.write_text(f(p.read_text(encoding='utf8')),encoding='utf8')
edit('scripts/session.gd',lambda s:s+'''
func loadout_cost(config: Dictionary) -> int:
	return int(gm.unit.stats.cost) + int(weapon(PRIMARY_IDS[config.primary]).get("costIncrement", 0)) + int(weapon("EF_BeamSaber_A").get("costIncrement", 0)) + (25 if config.shield else 0)
''')
def world(s):
 s=s.replace('var score := [0, 0]','var score := [0, 0]\nvar gauge := [0, 0]')
 s=s.replace('\tfor team in range(2):','\tgauge = [2000 * maxi(counts[0], counts[1]), 2000 * maxi(counts[0], counts[1])]\n\tfor team in range(2):',1)
 s=s.replace('\tscore[1 - actor.team] += 1','\tscore[1 - actor.team] += 1\n\tgauge[actor.team] = maxi(0, gauge[actor.team] - Session.loadout_cost(actor.config))')
 s=s.replace('if score[1 - actor.team] >= int(Session.room.get("target", 100)):', 'if gauge[actor.team] <= 0:')
 s=s.replace('"winner": -1 if score[0] == score[1] else (0 if score[0] > score[1] else 1)', '"gauge": gauge.duplicate(), "winner": -1 if gauge[0] == gauge[1] else (0 if gauge[0] > gauge[1] else 1)')
 return s
edit('scripts/battle_world.gd',world)
def screen(s):
 s=s.replace('var deploying := false','var deploying := false\nvar deployed_slot := 0\nvar ready_at := [0.0, 0.0, 0.0, 0.0]')
 s=s.replace('selection_remaining = 5.0 if first else 10.0','selection_remaining = 10.0\n\tif not first:\n\t\tready_at[deployed_slot] = world.elapsed + Session.loadout_cost(world.player.config) * 0.2')
 s=s.replace('button.disabled = not config.enabled','button.disabled = not config.enabled or float(ready_at[index]) > world.elapsed')
 s=s.replace('\tdeployment.find_child("Confirm", true, false).disabled = selection_remaining > 0 or not Session.formation[selected_formation].enabled','\t\tif float(ready_at[index]) > world.elapsed:\n\t\t\tbutton.text += " · 再出击 %.0fs" % (float(ready_at[index]) - world.elapsed)\n\tdeployment.find_child("Confirm", true, false).disabled = selection_remaining > 0 or not Session.formation[selected_formation].enabled or float(ready_at[selected_formation]) > world.elapsed')
 s=s.replace('if not deploying or selection_remaining > 0 or not Session.formation[selected_formation].enabled:', 'if not deploying or selection_remaining > 0 or not Session.formation[selected_formation].enabled or float(ready_at[selected_formation]) > world.elapsed:')
 s=s.replace('\tworld.player.configure(Session.formation[selected_formation])','\tdeployed_slot = selected_formation\n\tworld.player.configure(Session.formation[selected_formation])')
 s=s.replace('\tfor index in range(3):\n\t\tweapons[index].set_pressed_no_signal(player.slot == index)', '''	for index in range(3):
		weapons[index].set_pressed_no_signal(player.slot == index)
		var data: Dictionary = Session.weapon(player.weapon_ids[index])
		weapons[index].text = data.name
		weapons[index].icon = load(data.icon)
		weapons[index].expand_icon = true
		weapons[index].add_theme_constant_override("icon_max_width", 24)
	for pair in [["HP", player.hp, player.attributes.hp], ["EN", player.energy, player.attributes.en], ["Shield", player.shield_hp, player.attributes.shield]]:
		var bar = hud.get_node(str(pair[0]))
		bar.max_value = maxf(1, float(pair[2]))
		bar.value = float(pair[1])
	hud.get_node("Gauge").text = "战力 %d : %d" % [world.gauge[0], world.gauge[1]]''')
 return s
edit('scripts/battle_screen.gd',screen)
p=r/'scenes/battle/pages/battle_hud.tscn';s=p.read_text(encoding='utf8')
for i,key in enumerate(['HP','EN','Shield']):
 s+=f'\n[node name="{key}" type="ProgressBar" parent="."]\noffset_left = 20.0\noffset_top = {130+i*24}.0\noffset_right = 280.0\noffset_bottom = {148+i*24}.0\nmax_value = 100.0\nvalue = 100.0\nshow_percentage = false\nmouse_filter = 2\n'
s+='\n[node name="Gauge" type="Label" parent="."]\nanchors_preset = 10\nanchor_right = 1.0\noffset_top = 12.0\noffset_bottom = 44.0\nhorizontal_alignment = 1\ntext = "战力 100000 : 100000"\nmouse_filter = 2\n'
p.write_text(s,encoding='utf8')
# No longer offer kill-target selection for the strength-gauge match.
edit('scripts/menu_pages.gd', lambda s:s[:s.index('\tvar targets :=')] + s[s.index('\tvar durations :='): ] if '\tvar targets :=' in s else s)
edit('scripts/menu_pages.gd',lambda s:s.replace('阵营击破战','阵营战力战').replace('和胜利目标','与时限'))
edit('tests/port_flow.gd',lambda s:s.replace('screen.selection_remaining = 0\n\tscreen._deploy()','screen.selection_remaining = 0\n\tscreen.selected_formation = 2\n\tsession.formation[2].primary = 2\n\tscreen._deploy()'))