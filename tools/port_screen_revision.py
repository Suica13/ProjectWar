from pathlib import Path
p=Path('scripts/battle_screen.gd');s=p.read_text(encoding='utf8');a=s.index('\tvar layer := CanvasLayer.new()');b=s.index('\tresized.connect(_layout)',a)
code='''	var layer := CanvasLayer.new()
	add_child(layer)
	hud = load("res://scenes/battle/pages/battle_hud.tscn").instantiate()
	layer.add_child(hud)
	hud.draw.connect(_draw_overlay)
'''
for f in ['status','message_panel','message_text','resume_button','pause_button','weapon_bar']:
 code+='\t'+f+' = hud.find_child("'+''.join(x.title() for x in f.split('_'))+'", true, false)\n'
code+='''	pause_button.pressed.connect(toggle_pause)
	resume_button.pressed.connect(toggle_pause)
	hud.find_child("LeaveButton", true, false).pressed.connect(_return_to_room)
	for index in range(3):
		var button = hud.find_child("Weapon%d" % index, true, false)
		button.pressed.connect(func(): requested_slot = index)
		weapons.append(button)
	message_panel.hide()
	deployment = load("res://scenes/battle/pages/deployment.tscn").instantiate()
	hud.add_child(deployment)
	for index in range(4):
		deployment.find_child("Slot%d" % index, true, false).pressed.connect(func():
			selected_formation = index
			_update_deployment())
	var spawn = deployment.find_child("Spawn", true, false)
	for base in Session.city.bases:
		if int(base.owner) == 0:
			spawn.add_item("基地 " + str(base.name))
	spawn.item_selected.connect(func(index):
		selected_base = index
		deployment.find_child("Map", true, false).selected_base = index
		deployment.find_child("Map", true, false).queue_redraw())
	deployment.find_child("Map", true, false).base_selected.connect(func(index):
		selected_base = index
		spawn.select(index))
	deployment.find_child("Confirm", true, false).pressed.connect(_deploy)
	world.player.destroyed.connect(func(_actor, _attacker): _open_deployment(false))
	_open_deployment(true)
'''
s=s[:a]+code+s[b:]
s=s.replace('var ui_clock := 0.0','''var ui_clock := 0.0
var deployment: Control
var selected_formation := 0
var selected_base := 0
var selection_remaining := 0.0
var deploying := false''')
s=s.replace('if world == null or world.ended or world.suspended:', 'if world == null or world.ended or world.suspended or deploying:')
s=s.replace('func _process(delta: float) -> void:\n', '''func _process(delta: float) -> void:
	if deploying:
		selection_remaining = maxf(0, selection_remaining - delta)
		_update_deployment()
''')
s=s.replace('if world.ended or world.suspended:\n\t\treturn','if world.ended or world.suspended or deploying:\n\t\treturn')
s=s.replace('if world.ended:\n\t\treturn\n\tworld.suspended', 'if world.ended or deploying:\n\t\treturn\n\tworld.suspended')
s=s.replace('\t_clear_inputs()\n\tmessage_panel.show()', '\t_clear_inputs()\n\tdeploying = false\n\tdeployment.hide()\n\tmessage_panel.show()')
s=s.replace('机体损毁 · %.1f 秒后重新出击','机体损毁 · %.1f 秒后可重新选择出击')
s=s.replace('\tif player.slot == 1:', '\tif player.slot == 2:\n\t\tresource = "16 发连射 · 剩余 %d 发" % player.burst_left\n\tif player.slot == 1:')
s+='''
func _open_deployment(first: bool) -> void:
	deploying = true
	selection_remaining = 5.0 if first else 10.0
	if first:
		world.suspended = true
	_clear_inputs()
	deployment.show()
	for index in range(4):
		if Session.formation[index].enabled:
			selected_formation = index
			break
	_update_deployment()

func _update_deployment() -> void:
	deployment.find_child("Countdown", true, false).text = "选择准备 %.1f 秒" % selection_remaining if selection_remaining > 0 else "选择机体及己方基地，确认后出击"
	for index in range(4):
		var button = deployment.find_child("Slot%d" % index, true, false)
		var config: Dictionary = Session.formation[index]
		button.disabled = not config.enabled
		button.set_pressed_no_signal(index == selected_formation)
		button.text = "%d · 吉姆%s\\n%s" % [index + 1, "" if config.enabled else "（未编入）", Session.weapon(Session.PRIMARY_IDS[config.primary]).name]
	deployment.find_child("Confirm", true, false).disabled = selection_remaining > 0 or not Session.formation[selected_formation].enabled

func _deploy() -> void:
	if not deploying or selection_remaining > 0 or not Session.formation[selected_formation].enabled:
		return
	var bases: Array = Session.city.bases.filter(func(base): return int(base.owner) == 0)
	var base: Dictionary = bases[selected_base]
	world.player.configure(Session.formation[selected_formation])
	world.player.position = world.city.open_position(Vector2(base.x, base.y))
	world.player.path = PackedVector2Array()
	world.player.order_fire = false
	world.player.order_move = Vector2.ZERO
	world.camera.position = world.player.position
	world.suspended = false
	deploying = false
	deployment.hide()
	_clear_inputs()
'''
p.write_text(s,encoding='utf8')