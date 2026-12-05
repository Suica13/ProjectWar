from pathlib import Path
r=Path('F:/GodotProject/project-war')
p=r/'scripts/components/weapon_controller.gd';s=p.read_text('utf-8').replace('var secondary_held := false','var secondary_held := false\nvar secondary_charge := 0.0\nvar secondary_charge_slot := -1')
s=s.replace('jobs.clear(); special_stage = {}; counter_stance', 'secondary_charge = 0; secondary_charge_slot = -1\n\tjobs.clear(); special_stage = {}; counter_stance',1)
s=s.replace('jobs.clear(); combo = -1; charge_slot = -1; charge = 0;', 'jobs.clear(); combo = -1; charge_slot = -1; charge = 0; secondary_charge = 0; secondary_charge_slot = -1;')
s=s.replace('''		if actor.order_secondary and not secondary_held and actor.secondary_slot >= 0:
			trigger(actor.secondary_slot)''','''		if actor.secondary_slot >= 0:
			var secondary := weapon(actor.secondary_slot)
			var seconds := float(secondary.get("chargeSeconds", 0))
			if seconds > 0:
				if actor.order_secondary and weapon_ready[actor.secondary_slot] <= 0 and not actor.guarding:
					if secondary_charge_slot < 0: actor.feedback.emit(actor, "chargeStart", {})
					secondary_charge_slot = actor.secondary_slot; secondary_charge += delta
					if secondary_charge >= seconds and secondary_charge - delta < seconds: actor.feedback.emit(actor, "chargeReady", {})
				elif secondary_held and secondary_charge_slot >= 0:
					trigger(secondary_charge_slot, secondary_charge >= seconds); secondary_charge_slot = -1; secondary_charge = 0
			elif actor.order_secondary and not secondary_held: trigger(actor.secondary_slot)''')
s=s.replace('not jobs.is_empty() or charge_slot >= 0','not jobs.is_empty() or charge_slot >= 0 or secondary_charge_slot >= 0')
s+='''
func cycle_secondary() -> void:
	var choices: Array = actor.model.secondary_slots
	if choices.size() < 2: return
	var next := (choices.find(actor.secondary_slot) + 1) % choices.size()
	actor.secondary_slot = int(choices[next]); secondary_charge = 0; secondary_charge_slot = -1
	jobs = jobs.filter(func(job): return int(job.slot) == actor.slot)
	weapon_ready[actor.secondary_slot] = maxf(0.1, weapon_ready[actor.secondary_slot])
	lock_targets[actor.secondary_slot] = null; lock_progress[actor.secondary_slot] = 0.0
	actor.feedback.emit(actor, "switchRanged", {})
''';p.write_text(s,'utf-8')
p=r/'scripts/battle_world.gd';s=p.read_text('utf-8').replace('var blade_trails','var combat_fx\nvar blade_trails',1)
s=s.replace('\tremaining = float(Session.room', '\tcombat_fx = load("res://scripts/components/combat_effects.gd").new(); combat_fx.world = self; add_child(combat_fx)\n\tremaining = float(Session.room',1)
a=s.index('func _draw() -> void:');b=s.index('func _feedback',a);s=s[:a]+s[b:]
s=s.replace('\tqueue_redraw()','\tcombat_fx.queue_redraw()')
s=s.replace('if command.get("reload", false):','if command.get("cycle_secondary", false): actor.arsenal.cycle_secondary()\n\tif command.get("reload", false):')
p.write_text(s,'utf-8')
p=r/'scripts/components/projectile_system.gd';s=p.read_text('utf-8').replace('var flames: Array = []','var flames: Array = []\nvar tethers: Array = []')
s=s.replace('if weapon.get("type", "") == "melee" or weapon.has("melee_stage"):', 'if weapon.has("melee_stage") or weapon.get("type", "") == "melee" and not weapon.get("projectile", {}).has("tether"):')
s=s.replace('\tvar count := maxi(1, int(weapon.get("pellets", 1)))','''	if data.has("tether"):
		tethers.append({"owner": actor, "weapon": weapon, "age": 0.0, "angle": direction.angle()})
	var count := maxi(1, int(weapon.get("pellets", 1)))''')
s=s.replace('\t_step_flames(delta)','''	for index in range(tethers.size() - 1, -1, -1):
		var tether: Dictionary = tethers[index]
		tether.age += delta
		var spec: Dictionary = tether.weapon.projectile.tether
		var extension := float(tether.weapon.tuning.range) / float(tether.weapon.tuning.speed)
		if tether.owner.hp <= 0 or tether.age >= extension + float(spec.hold) + float(spec.retract): tethers.remove_at(index)
	_step_flames(delta)''',1)
s=s.replace('if data.get("texture", "").is_empty(): continue\n\t\tvar tex := texture(data.texture)', 'if data.get("texture", "").is_empty() or data.has("tether"): continue\n\t\tvar tex := texture(data.texture)')
pos=s.index('\n\tdraw_set_transform(Vector2.ZERO)\nfunc shield_ray')
s=s[:pos]+'''
	for tether in tethers:
		var w: Dictionary = tether.weapon
		var data: Dictionary = w.projectile
		var spec: Dictionary = data.tether
		var extension := float(w.tuning.range) / float(w.tuning.speed)
		var reach := float(w.tuning.range) * minf(1, tether.age / extension) * minf(1, (extension + float(spec.hold) + float(spec.retract) - float(tether.age)) / maxf(0.01, float(spec.retract)))
		var origin: Vector2 = tether.owner.visual.muzzle_position(int(w.get("runtime_slot", tether.owner.slot)))
		var point := origin + Vector2.from_angle(float(tether.angle)) * reach
		draw_set_transform(Vector2.ZERO)
		draw_line(origin, point, Color(str(spec.get("color", "#a58b66"))), float(spec.get("width", 1)) * 2.6, true)
		var tex := texture(data.texture)
		var size := tex.get_size() * float(data.get("scale", 1)) * 2.6
		draw_set_transform(point, float(tether.angle) + PI / 2)
		draw_texture_rect(tex, Rect2(-size / 2, size), false)
'''+s[pos:]
s=s.replace('''		if flame.fx <= 0:
			world.asset_effect(str(spec.effect), flame.position, actor.facing)
			flame.fx = 0.2
''','')
p.write_text(s,'utf-8')
p=r/'scripts/battle_screen.gd';s=p.read_text('utf-8').replace('KEY_R:\n','KEY_E:\n\t\t\t\tworld.player.arsenal.cycle_secondary()\n\t\t\tKEY_R:\n',1).replace('Q 副武器 · M','Q 副武器 · E 切换副武器 · M');p.write_text(s,'utf-8')
p=r/'scripts/core/game_audio.gd';s=p.read_text('utf-8').replace('Engine.max_fps = int(Session.settings.fps)','Engine.max_fps = int(Session.settings.fps)\n\tif OS.has_feature("android"): DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_LANDSCAPE if Session.settings.rotationLock else DisplayServer.SCREEN_SENSOR)');p.write_text(s,'utf-8')