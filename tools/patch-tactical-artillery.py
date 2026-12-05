from pathlib import Path
r=Path('F:/GodotProject/project-war')
p=r/'scripts/components/weapon_controller.gd';s=p.read_text('utf-8').replace('var counter_stance := false','var counter_stance := false\nvar channel_remaining := 0.0\nvar channel_target := Vector2.ZERO')
s=s.replace('switch_remaining = 0\n','switch_remaining = 0; channel_remaining = 0\n',1).replace('switch_remaining = maxf(0, switch_remaining - delta)','switch_remaining = maxf(0, switch_remaining - delta)\n\tchannel_remaining = maxf(0, channel_remaining - delta)',1)
s=s.replace('jobs.clear(); combo = -1; charge_slot', 'jobs.clear(); channel_remaining = 0; combo = -1; charge_slot',1)
s=s.replace('if actor.hp <= 0 or actor.stun_remaining > 0 or actor.guarding or weapon_ready[index]', 'if actor.hp <= 0 or actor.stun_remaining > 0 or actor.guarding or channel_remaining > 0 or weapon_ready[index]',1)
s=s.replace('shot["guidance_target"] = guided_target(index)','''shot["guidance_target"] = guided_target(index)
	if w.has("mortar"):
		channel_remaining = float(w.mortar.get("channel", 3)); channel_target = actor.order_target
		shot["runtime_ground_target"] = channel_target''')
s=s.replace('\tvar clip = w.get("clip")','\tweapon_ready[index] = maxf(weapon_ready[index], channel_remaining)\n\tvar clip = w.get("clip")',1)
s+='''
func request_artillery(index: int, target: Vector2) -> bool:
	if index < 0 or index >= actor.weapon_ids.size(): return false
	var w := weapon(index)
	if not w.has("mortar") or not (index in actor.model.main_slots or index in actor.model.secondary_slots): return false
	if not target.is_finite() or target.x < 0 or target.y < 0 or target.x > Session.city.width or target.y > Session.city.height or actor.position.distance_to(target) > float(w.mortar.range): return false
	actor.order_target = target
	return trigger(index)
''';p.write_text(s,'utf-8')
p=r/'scripts/components/unit_motor.gd';s=p.read_text('utf-8').replace('var direction: Vector2 = actor.order_move.limit_length()', '''var direction: Vector2 = actor.order_move.limit_length()
	if actor.arsenal.channel_remaining > 0:
		direction = Vector2.ZERO; actor.boosting = false; actor.guarding = false; actor.facing = actor.position.angle_to_point(actor.arsenal.channel_target)''');p.write_text(s,'utf-8')
p=r/'scripts/network/local_battle_transport.gd';s=p.read_text('utf-8').replace('if command.has("slot"):', 'if command.has("artillery_slot"): accepted.artillery_slot = int(command.artillery_slot)\n\tif command.has("slot"):',1);p.write_text(s,'utf-8')
p=r/'scripts/battle_world.gd';s=p.read_text('utf-8').replace('if command.get("cycle_secondary", false):','if command.has("artillery_slot"): actor.arsenal.request_artillery(int(command.artillery_slot), actor.order_target)\n\tif command.get("cycle_secondary", false):',1);p.write_text(s,'utf-8')
p=r/'scripts/components/projectile_system.gd';s=p.read_text('utf-8').replace('var target: Vector2 = actor.order_target','var target: Vector2 = weapon.get("runtime_ground_target", actor.order_target)',1)
s=s.replace('p["flight"] = maxf(0.1, p.life)','p["flight"] = maxf(0.1, p.life)\n\t\t\tif weapon.has("mortar"): p.start = target; p.position = target',1)
s=s.replace('\tfor p in active:\n\t\tvar data: Dictionary = p.weapon.projectile','''	for p in active:
		if p.weapon.has("mortar"):
			var radius := float(p.weapon.mortar.get("blastRadius", 100))
			var color := Color("c9b780") if p.owner.team == world.player.team else Color("d97875")
			draw_set_transform(p.destination)
			draw_circle(Vector2.ZERO, radius, Color(color, 0.05))
			draw_arc(Vector2.ZERO, radius, 0, TAU, 32, Color(color, 0.5), 2)
			draw_arc(Vector2.ZERO, radius * 0.88, -PI/2, -PI/2 + TAU * clampf(p.age / p.flight, 0, 1), 32, color, 2)
			if p.life > 0.75: continue
		var data: Dictionary = p.weapon.projectile''',1)
s=s.replace('\t\tdraw_set_transform(p.position + p.direction', '\t\tif p.weapon.has("mortar"): elevation = p.life * 700\n\t\tdraw_set_transform(p.position + p.direction',1);p.write_text(s,'utf-8')
p=r/'scripts/deployment_map.gd';s=p.read_text('utf-8').replace('signal target_selected(point)','signal target_selected(point)\nsignal target_cancelled\nvar artillery_spec: Dictionary = {}\nvar target_cursor := Vector2.ZERO')
s=s.replace('\tvar points: Array = map.points', '''	if not artillery_spec.is_empty() and is_instance_valid(world):
		var origin: Vector2 = rect.position + world.player.position * factor
		draw_arc(origin, float(artillery_spec.range) * factor.x, 0, TAU, 64, Color("c9b780"), 2)
		var valid: bool = world.player.position.distance_to(target_cursor) <= float(artillery_spec.range)
		draw_arc(rect.position + target_cursor * factor, float(artillery_spec.get("radius", 150)) * factor.x, 0, TAU, 32, Color("c9b780") if valid else Color("d97875"), 2)
	var points: Array = map.points''',1)
s=s.replace('if event is InputEventMouseButton and event.pressed:', '''if event is InputEventMouseMotion and not artillery_spec.is_empty():
		var rect := map_rect(); target_cursor = (event.position - rect.position) / rect.size * Vector2(9600, 6000); queue_redraw()
	if event is InputEventMouseButton and event.pressed:
		if not artillery_spec.is_empty():
			if event.button_index == MOUSE_BUTTON_RIGHT: target_cancelled.emit(); accept_event(); return
			if event.button_index == MOUSE_BUTTON_LEFT:
				var rect := map_rect(); target_selected.emit((event.position - rect.position) / rect.size * Vector2(9600, 6000)); accept_event(); return''',1);p.write_text(s,'utf-8')
p=r/'scripts/battle_screen.gd';s=p.read_text('utf-8').replace('var tactical: Control','var artillery_slot := -1\nvar tactical: Control')
s=s.replace('tactical.find_child("Map", true, false).world = world','''tactical.find_child("Map", true, false).world = world
	tactical.find_child("Map", true, false).target_selected.connect(_artillery_target)
	tactical.find_child("Map", true, false).target_cancelled.connect(_toggle_map)''',1)
s=s.replace('\tif requested_slot >= 0:', '''	var mortar_slot := world.player.slot if command.fire else (world.player.secondary_slot if command.secondary else -1)
	if mortar_slot >= 0 and world.player.weapon_data(mortar_slot).has("mortar"):
		command.fire = false; command.secondary = false
		if world.player.arsenal.weapon_ready[mortar_slot] <= 0 and world.player.arsenal.channel_remaining <= 0:
			_open_artillery(mortar_slot); return
	if requested_slot >= 0:''',1)
s=s.replace('\ttactical.visible = not tactical.visible\n\t_clear_inputs()', '\ttactical.visible = not tactical.visible\n\tartillery_slot = -1; tactical.find_child("Map", true, false).artillery_spec = {}\n\ttactical.find_child("Title", true, false).text = "战术地图 · 新都市"\n\t_clear_inputs()',1)
s+='''
func _open_artillery(slot: int) -> void:
	artillery_slot = slot; tactical.show(); _clear_inputs()
	tactical.find_child("Map", true, false).artillery_spec = world.player.weapon_data(slot).mortar
	tactical.find_child("Title", true, false).text = "选择炮击地点 · 左键确认 / 右键取消"
	tactical.find_child("Map", true, false).queue_redraw()
func _artillery_target(point: Vector2) -> void:
	if artillery_slot < 0: return
	var spec: Dictionary = world.player.weapon_data(artillery_slot).mortar
	if point.x < 0 or point.y < 0 or point.x > Session.city.width or point.y > Session.city.height or world.player.position.distance_to(point) > float(spec.range): return
	world.submit_command(world.player.actor_id, {"target": point, "artillery_slot": artillery_slot, "move": Vector2.ZERO})
	tactical.hide(); artillery_slot = -1; tactical.find_child("Map", true, false).artillery_spec = {}
''';p.write_text(s,'utf-8')