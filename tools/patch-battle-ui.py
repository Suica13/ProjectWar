from pathlib import Path
p=Path('scripts/battle_screen.gd');s=p.read_text(encoding='utf-8')
s=s.replace('var deploying := false','''var deploying := false
var secondary_input := false
var tactical: Control
var spawn_choices: Array = []
var feed: Array = []
var impact := 0.0
var notice_age := 0.0
var intro_remaining := 0.0
var first_deployment := true''')
s=s.replace('world.match_finished.connect(_show_result)','''world.match_finished.connect(_show_result)
	world.combat_event.connect(_combat_event)
	for actor in world.actors: actor.destroyed.connect(_kill_feed)''')
s=s.replace('for index in range(3):','for index in range(5):',1).replace('button.pressed.connect(func(): requested_slot = index)','button.pressed.connect(func():\n\t\t\tif index < world.player.model.main_slots.size(): requested_slot = int(world.player.model.main_slots[index]))',1)
s=s.replace('\tmessage_panel.hide()','''	hud.get_node("Secondary").button_down.connect(func(): secondary_input = true)
	hud.get_node("Secondary").button_up.connect(func(): secondary_input = false)
	hud.get_node("MapButton").pressed.connect(_toggle_map)
	hud.find_child("SettingsButton", true, false).pressed.connect(func():
		var settings = load("res://scenes/shared/settings.tscn").instantiate()
		settings.theme = theme; hud.add_child(settings))
	tactical = load("res://scenes/battle/pages/tactical_map.tscn").instantiate()
	tactical.find_child("Map", true, false).world = world
	tactical.find_child("Close", true, false).pressed.connect(_toggle_map)
	hud.add_child(tactical); tactical.hide()
	message_panel.hide()''',1).replace('hud.get_node("Secondary")','hud.get_node("WeaponBar/Secondary")')
a=s.index('\tfor base in Session.city.bases:');b=s.index('\tspawn.item_selected.connect',a);s=s[:a]+'\tdeployment.find_child("Map", true, false).world = world\n\t_refresh_spawns()\n'+s[b:]
s=s.replace('world.player.destroyed.connect(func(_actor, _attacker): _open_deployment(false))','world.player.destroyed.connect(func(_actor, _attacker): _open_deployment(false))')
s=s.replace('pause_button.position = Vector2(width - right - 160, top + 16)','pause_button.position = Vector2(left + 16, top + 16)')
s=s.replace('weapon_bar.position = Vector2((width - weapon_bar.size.x + left - right) / 2, height - 62 - bottom)','''weapon_bar.position = Vector2(width - right - weapon_bar.size.x - 20, height - 76 - bottom)
	hud.get_node("Vitals").position = Vector2(left + 20, height - (300 if touch_mode else 132) - bottom)''')
s=s.replace('"guard": Vector2(width - 85, height - 235), "reload": Vector2(width - 200, height - 245)}','"guard": Vector2(width - 85, height - 245), "reload": Vector2(width - 200, height - 250), "secondary": Vector2(width - 320, height - 250)}')
s=s.replace('if world == null or world.ended or world.suspended or deploying:', 'if world == null or world.ended or world.suspended or deploying or intro_remaining > 0 or tactical.visible:',1)
s=s.replace('"guard": guard_input or Input.is_physical_key_pressed(KEY_SPACE)}','"guard": guard_input or Input.is_physical_key_pressed(KEY_SPACE),\n\t\t"secondary": secondary_input or Input.is_physical_key_pressed(KEY_Q)}')
a=s.index('func _process(');b=s.index('func _input(',a)
s=s[:a]+'''func _process(delta: float) -> void:
	impact = maxf(0, impact - delta * 1.7)
	if impact > 0 and not world.suspended:
		world.camera.offset = Vector2(randf_range(-5, 5), randf_range(-5, 5)) * impact
	else: world.camera.offset = Vector2.ZERO
	notice_age = maxf(0, notice_age - delta)
	if intro_remaining > 0:
		intro_remaining = maxf(0, intro_remaining - delta)
		hud.get_node("Notice").text = "作战开始" if intro_remaining < 2.5 else "降下准备"
		if intro_remaining == 0:
			world.suspended = false
			world.player.invulnerable = 3.0
	elif notice_age == 0: hud.get_node("Notice").text = ""
	if deploying:
		selection_remaining = maxf(0, selection_remaining - delta)
		_update_deployment()
	ui_clock += delta
	if ui_clock < 0.1: return
	ui_clock = 0
	for node in [status, weapon_bar, hud.get_node("Vitals"), hud.get_node("Gauge"), hud.get_node("TeamA"), hud.get_node("TeamB")]:
		node.visible = not deploying
	var player = world.player
	status.text = "%s  |  %s" % [player.model.unit.name, "防御" if player.guarding else ("推进过热" if player.boost_exhausted else "")]
	if Session.settings.performanceStats: status.text += "  %d FPS  CPU %.1fms  弹丸 %d" % [Engine.get_frames_per_second(), world.physics_usec / 1000.0, world.projectiles.size()]
	var mains: Array = player.model.main_slots
	for index in range(weapons.size()):
		weapons[index].visible = index < mains.size()
		if index >= mains.size(): continue
		var slot := int(mains[index])
		_update_weapon_button(weapons[index], slot, str(index + 1))
		weapons[index].set_pressed_no_signal(player.slot == slot)
	var secondary: Button = hud.get_node("WeaponBar/Secondary")
	secondary.visible = player.secondary_slot >= 0
	if secondary.visible: _update_weapon_button(secondary, player.secondary_slot, "Q")
	for pair in [["HP", player.hp, player.attributes.hp], ["EN", player.energy, player.attributes.en], ["Shield", player.shield_hp, player.attributes.shield], ["DP", player.dp, player.model.unit.get("duel", {}).get("dpMax", 1000)], ["Boost", player.boost_heat, player.model.unit.get("boostCapacity", 100)]]:
		var bar: ProgressBar = hud.get_node("Vitals/" + str(pair[0]))
		bar.max_value = maxf(1, float(pair[2])); bar.value = float(pair[1])
		bar.get_child(0).text = "%s  %d / %d" % [pair[0], pair[1], pair[2]]
		bar.modulate = Color("ff795c") if pair[0] in ["DP", "Boost"] else Color("71d6f1")
	hud.get_node("Gauge").text = "%02d:%02d" % [int(world.remaining) / 60, int(world.remaining) % 60]
	for index in range(2):
		var bar: ProgressBar = hud.get_node("TeamA" if index == 0 else "TeamB")
		bar.max_value = 2000 * maxi(int(Session.room.team_size), int(Session.room.enemies)); bar.value = world.gauge[index]
		bar.get_child(0).text = "%s  %d / %d" % ["队伍 A" if index == 0 else "队伍 B", world.gauge[index], bar.max_value]
	if tactical.visible: tactical.find_child("Map", true, false).queue_redraw()
	hud.queue_redraw()
	_layout()

func _update_weapon_button(button: Button, slot: int, key: String) -> void:
	var player = world.player
	var data: Dictionary = player.weapon_data(slot)
	var resource := "近接格斗" if data.get("type", "") == "melee" else "EN %d" % player.energy
	if player.capacity(slot) > 0: resource = "%d / %d" % [player.ammo[slot], player.capacity(slot)]
	if data.get("heat") is Dictionary: resource = "热量 %d%%" % player.arsenal.heats[slot]
	if player.arsenal.locked[slot]: resource = "过热 · " + resource
	if player.arsenal.reloads[slot] > 0: resource = "装填 %.1fs" % player.arsenal.reloads[slot]
	if player.arsenal.charge_slot == slot: resource = "蓄力 %d%%" % mini(100, int(player.arsenal.charge / maxf(0.1, float(data.get("chargeSeconds", 1))) * 100))
	button.text = "[%s] %s\\n%s" % [key, data.name, resource]
	var icon_path := str(data.get("icon", ""))
	if not icon_path.is_empty(): button.icon = load(icon_path)
	button.expand_icon = true; button.add_theme_constant_override("icon_max_width", 24)

'''+s[b:]
s=s.replace('KEY_1, KEY_2, KEY_3:\n\t\t\t\trequested_slot = event.physical_keycode - KEY_1','''KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
				var index := event.physical_keycode - KEY_1
				if index < world.player.model.main_slots.size(): requested_slot = int(world.player.model.main_slots[index])
			KEY_M:
				_toggle_map()''')
s=s.replace('if world.ended or world.suspended or deploying:\n\t\treturn','if world.ended or world.suspended or deploying or tactical.visible:\n\t\treturn',1)
s=s.replace('requested_slot = index\n\t\telse:', 'requested_slot = int(world.player.model.main_slots[index]) if index < world.player.model.main_slots.size() else -1\n\t\telse:')
s=s.replace('guard_input = false\n\tfor touch','guard_input = false\n\tsecondary_input = false\n\tfor touch').replace('\t\t\t"guard":\n\t\t\t\tguard_input = true','\t\t\t"guard":\n\t\t\t\tguard_input = true\n\t\t\t"secondary":\n\t\t\t\tsecondary_input = true')
s=s.replace('\ttouches.clear()','\tsecondary_input = false\n\ttouches.clear()')
s=s.replace('"guard": false})','"guard": false, "secondary": false})')
s=s.replace('if world.ended or deploying:\n\t\treturn','if tactical.visible:\n\t\t_toggle_map(); return\n\tif world.ended or deploying:\n\t\treturn')
s=s.replace('1 / 2 / 3 切换武器','1—5 切换武器 · Q 副武器 · M 战术地图')
s=s.replace('"reload": "装填"}', '"reload": "装填", "secondary": "副武器"}')
s=s.replace('\tvar font := get_theme_default_font()','''	var font := get_theme_default_font()
	if impact > 0: hud.draw_rect(get_viewport_rect(), Color(0.8, 0.05, 0.02, impact * 0.16))
	var center := get_viewport_rect().size / 2
	if world.player.arsenal.charge_slot >= 0: hud.draw_arc(center, 28, 0, TAU, 48, Color("78deff"), 2)
	if not touch_mode:
		var cursor := get_viewport().get_mouse_position()
		hud.draw_arc(cursor, 10, 0, TAU, 24, Color(1, 1, 1, 0.7), 1)
		hud.draw_line(cursor - Vector2(16, 0), cursor + Vector2(16, 0), Color(1, 1, 1, 0.5))''',1)
s=s.replace('\tselection_remaining = 10.0','\tselection_remaining = 10.0\n\tfirst_deployment = first\n\t_refresh_spawns()')
s=s.replace('button.text = "%d · 吉姆%s\\n%s" % [index + 1, "" if config.enabled else "（未编入）", Session.weapon(Session.PRIMARY_IDS[config.primary]).name]','''var data: Dictionary = Session.model(config)
		button.text = "%d · %s%s\\n%d COST · %.0fS" % [index + 1, data.unit.name, "" if config.enabled else "（未编入）", Session.loadout_cost(config), Session.loadout_cost(config) / 5.0]
		button.icon = load(str(data.unit.materials.icon)); button.expand_icon = true; button.add_theme_constant_override("icon_max_width", 56)''')
s=s.replace('var bases: Array = Session.city.bases.filter(func(base): return int(base.owner) == 0)\n\tvar base: Dictionary = bases[selected_base]', 'var base: Dictionary = spawn_choices[clampi(selected_base, 0, spawn_choices.size() - 1)]')
s=s.replace('\tworld.suspended = false\n\tdeploying = false','\tworld.suspended = first_deployment\n\tintro_remaining = 6.5 if first_deployment else 0.0\n\tdeploying = false')
s+='''
func _refresh_spawns() -> void:
	spawn_choices = Session.city.bases.filter(func(base): return int(base.owner) == world.player.team).duplicate()
	for point in world.control_points:
		if int(point.owner) == world.player.team: spawn_choices.append(point)
	var select: OptionButton = deployment.find_child("Spawn", true, false)
	select.clear()
	for point in spawn_choices: select.add_item("出击地点 " + str(point.get("name", point.get("id", "据点"))))
	selected_base = clampi(selected_base, 0, spawn_choices.size() - 1); select.select(selected_base)
	deployment.find_child("Map", true, false).spawn_choices = spawn_choices

func _toggle_map() -> void:
	if deploying or world.ended: return
	tactical.visible = not tactical.visible
	_clear_inputs()

func _combat_event(actor, event: String, details: Dictionary) -> void:
	if actor != world.player: return
	if event in ["hit", "shieldHit", "stagger", "daze", "stun"]:
		impact = 1.0 if event == "hit" else 0.45
	if event in ["stagger", "daze", "stun", "shieldBreak", "empty"]:
		hud.get_node("Notice").text = {"stagger": "失衡", "daze": "硬直", "stun": "电击", "shieldBreak": "盾牌破坏", "empty": "能量不足"}[event]
		notice_age = 1.2

func _kill_feed(actor, attacker) -> void:
	var killer: String = attacker.model.unit.name if is_instance_valid(attacker) else "战场"
	feed.push_front("%s  →  %s" % [killer, actor.model.unit.name])
	if feed.size() > 5: feed.pop_back()
	hud.get_node("Feed").text = "\\n".join(feed)
'''
p.write_text(s,encoding='utf-8')