from pathlib import Path
p=Path('scripts/battle_world.gd');s=p.read_text(encoding='utf8')
s=s.replace('signal score_changed','signal score_changed\nsignal combat_event(actor, event, details)')
s=s.replace('const AI_PER_TICK := 10','const AI_PER_TICK := 34').replace('const PATHS_PER_TICK := 2','const PATHS_PER_TICK := 4').replace('const MAX_PROJECTILES := 1200','const MAX_PROJECTILES := 2400')
s=s.replace('var textures: Dictionary = {}','var textures: Dictionary = {}\nvar projectile_system\nvar ai\nvar control_points: Array = []\nvar objective_clock := 0.0')
s=s.replace('\tadd_child(city)\n','''	add_child(city)
	control_points = Session.city.points.duplicate(true)
	for point in control_points:
		point["owner"] = -1
		point["capturing"] = -1
		point["progress"] = 0.0
		point["radius"] = 220.0
	city.control_points = control_points
	projectile_system = load("res://scripts/components/projectile_system.gd").new()
	projectile_system.world = self
	add_child(projectile_system)
	projectiles = projectile_system.active
	ai = load("res://scripts/components/battle_ai.gd").new()
	ai.world = self
	add_child(ai)
''',1)
a=s.index('\t\t\tvar config: Dictionary =');b=s.index('\t\t\tactor.config = config',a)
s=s[:a]+'''			var choices := ["RGM_79", "RGM_79_G", "RX_78_2", "RX_77_2", "RX_75", "Type61"] if team == 0 else ["MS_06F", "MS_07B", "MS_09", "MS_06K", "MSM_03", "Dopp"]
			var config: Dictionary = Session.default_config(choices[index % choices.size()])
			if actor.is_player:
				config = Session.formation.filter(func(item): return item.enabled)[0].duplicate(true)
'''+s[b:]
s=s.replace('\t\t\tactor.destroyed.connect(_destroyed)','\t\t\tactor.destroyed.connect(_destroyed)\n\t\t\tactor.feedback.connect(_feedback)')
s=s.replace('\tadd_child(camera)','\tadd_child(camera)\n\tvar listener := AudioListener2D.new()\n\tcamera.add_child(listener)\n\tlistener.make_current()')
s=s.replace('\tactor.order_fire = command.get("fire", false) == true','\tactor.order_fire = command.get("fire", false) == true\n\tactor.order_secondary = command.get("secondary", false) == true')
s=s.replace('actor.switch_weapon(clampi(int(command.slot), 0, 2))','actor.switch_weapon(clampi(int(command.slot), 0, actor.weapon_ids.size() - 1))')
s=s.replace('\t_step_projectiles(delta)','\tprojectile_system.step(delta)\n\tobjective_clock += delta\n\tif objective_clock >= 0.1:\n\t\t_step_objectives(objective_clock)\n\t\tobjective_clock = 0')
a=s.index('func _think(');b=s.index('func line_clear(',a);s=s[:a]+'''func _think(actor) -> void:
	ai.think(actor)

'''+s[b:]
a=s.index('func _fire(');b=s.index('func _effect(',a);s=s[:a]+'''func _fire(actor, origin: Vector2, direction: Vector2, weapon_data: Dictionary) -> void:
	if ended or actor.hp <= 0: return
	projectile_system.fire(actor, origin, direction, weapon_data)

'''+s[b:]
s=s.replace('Session.gm.effects', 'Catalog.effects')
s=s.replace('if audio_enabled and not data.sounds.is_empty()', 'if audio_enabled and not data.get("sounds", []).is_empty()')
a=s.index('\tfor p in projectiles:',s.index('func _draw()'));b=s.index('\tfor effect in effects:',a);s=s[:a]+s[b:]
s+='''
func _feedback(actor, event: String, details: Dictionary) -> void:
	combat_event.emit(actor, event, details)
	var key := event
	var bus := "Sfx"
	if event == "footstep":
		key = "zakuFootstep" if "ZEON" in actor.model.unit.tags else "footstep"
		bus = "Footsteps"
	elif event in ["boost", "boostStart"]: bus = "Propulsion"
	var sound = actor.model.audio.get(key, Catalog.audio.get(key))
	if sound != null: GameAudio.play_at(sound, actor.position, player.position, bus)
	var effects_by_event := {"boostStart": "Boost_Start", "stun": "Stun_1", "daze": "Daze_1", "stagger": "Stagger_1", "burn": "Burned_1", "shieldBreak": "Explosion_Hit_1"}
	if effects_by_event.has(event): asset_effect(effects_by_event[event], actor.position, actor.facing)
	if event == "meleeSwing":
		for effect in details.get("effects", []): asset_effect(effect, actor.position + Vector2.from_angle(actor.facing) * 80, actor.facing)
		GameAudio.play_at(details.get("weapon", {}).get("sound", ""), actor.position, player.position)

func _step_objectives(delta: float) -> void:
	for point in control_points:
		var owner := -1
		var contested := false
		for actor in spatial.nearby(Vector2(point.x, point.y), float(point.radius)):
			if owner >= 0 and owner != actor.team: contested = true; break
			owner = actor.team
		if contested: continue
		if owner < 0:
			point.progress = maxf(0, point.progress - delta / 24) if int(point.owner) < 0 else minf(1, point.progress + delta / 24)
		elif int(point.owner) == owner:
			point.progress = minf(1, point.progress + delta / 8)
		elif int(point.owner) >= 0:
			point.progress = maxf(0, point.progress - delta / 8)
			if point.progress == 0: point.owner = -1; point.capturing = owner
		elif int(point.capturing) != owner:
			point.progress = maxf(0, point.progress - delta / 8)
			if point.progress == 0: point.capturing = owner
		else:
			point.progress = minf(1, point.progress + delta / 8)
			if point.progress == 1: point.owner = owner
	for base in Session.city.bases:
		for actor in spatial.nearby(Vector2(base.x, base.y), 260):
			if actor.team != int(base.owner) or actor.order_fire or actor.boosting: continue
			actor.hp = minf(actor.attributes.hp, actor.hp + actor.attributes.hp * 0.025 * delta)
			actor.energy = minf(actor.attributes.en, actor.energy + actor.attributes.en * 0.08 * delta)
	city.queue_redraw()
'''
p.write_text(s,encoding='utf8')
p=Path('scripts/city_map.gd');s=p.read_text(encoding='utf8').replace('extends Node2D','extends Node2D\nvar control_points: Array = []');s=s.replace('for point in Session.city.points:', 'for point in control_points:').replace('Color("ddc679"), 3)', 'Color("54b8e0") if int(point.owner) == 0 else (Color("e07a69") if int(point.owner) == 1 else Color("ddc679")), 3)');p.write_text(s,encoding='utf8')