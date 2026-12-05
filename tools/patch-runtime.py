from pathlib import Path
p=Path('scripts/components/projectile_system.gd');s=p.read_text(encoding='utf-8').replace('func step(delta: float) -> void:\n','func step(delta: float) -> void:\n\t_intercept(delta)\n',1)
s=s.replace('\t\tvar weapon: Dictionary = p.weapon\n\t\tvar data:', '\t\tif p.life <= 0:\n\t\t\tactive.remove_at(index); pool.append(p); continue\n\t\tvar weapon: Dictionary = p.weapon\n\t\tvar data:',1)
s+='''
func _intercept(delta: float) -> void:
	var cells := {}
	var missiles: Array = []
	for p in active:
		if p.hp > 0 and p.life > 0: missiles.append(p)
		if "vulcan" in str(p.weapon.get("category", "")) or p.weapon.get("parameters", {}).get("kind", "") == "head_vulcan":
			var cell := Vector2i(Vector2(p.position) / 256)
			if not cells.has(cell): cells[cell] = []
			cells[cell].append(p)
	for missile in missiles:
		if not "vulcan" in missile.weapon.projectile.get("interceptedBy", ["melee", "vulcan"]): continue
		var cell := Vector2i(Vector2(missile.position) / 256)
		for x in range(-1, 2):
			for y in range(-1, 2):
				for bullet in cells.get(cell + Vector2i(x, y), []):
					if bullet.owner.team == missile.owner.team or bullet.life <= 0 or missile.life <= 0: continue
					var relative: Vector2 = bullet.position - missile.position
					var travel: Vector2 = (bullet.direction * bullet.speed - missile.direction * missile.speed) * delta
					var t := clampf(-relative.dot(travel) / maxf(0.0001, travel.length_squared()), 0, 1)
					if (relative + travel * t).length_squared() > 900: continue
					if not world.line_clear(bullet.position, missile.position): continue
					missile.hp -= float(bullet.weapon.get("damage", 0)); bullet.life = 0
					if missile.hp <= 0:
						missile.life = 0; world.asset_effect("Explosion_Hit_1", missile.position)
'''
p.write_text(s,encoding='utf-8')
p=Path('scripts/combat_actor.gd');s=p.read_text(encoding='utf-8').replace('render_accumulator >= 1.0 / 30.0','render_accumulator >= 1.0 / (20.0 if Session.settings.graphicsQuality == "performance" else 30.0)')
s=s.replace('\tvar color := Color("69d6ef")','\tif Session.settings.shadows:\n\t\tdraw_set_transform(Vector2(10, 12), 0, Vector2(1, 0.55)); draw_circle(Vector2.ZERO, 38, Color(0, 0, 0, 0.25)); draw_set_transform(Vector2.ZERO)\n\tvar color := Color("69d6ef")')
p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_world.gd');s=p.read_text(encoding='utf-8').replace('\t\t_step_objectives(objective_clock)','\t\t_step_objectives(objective_clock)\n\t\tGameAudio.update_engines(actors, player.position)');p.write_text(s,encoding='utf-8')
p=Path('scripts/core/game_audio.gd');s=p.read_text(encoding='utf-8').replace('var recent: Dictionary = {}','var recent: Dictionary = {}\nvar engines: Array[AudioStreamPlayer2D] = []')
s=s.replace('\tSession.settings_changed.connect(apply_settings)','''	for index in range(12):
		var voice := AudioStreamPlayer2D.new(); voice.bus = "Propulsion"; voice.max_distance = 1200; add_child(voice); engines.append(voice)
	Session.settings_changed.connect(apply_settings)''')
s=s.replace('\tfor voice in pool: voice.stop()','\tfor voice in pool + engines: voice.stop()')
s+='''
func update_engines(actors: Array, listener: Vector2) -> void:
	if not enabled: return
	var active: Array = actors.filter(func(actor): return actor.hp > 0 and actor.boosting and actor.position.distance_squared_to(listener) < 1440000)
	active.sort_custom(func(a, b): return a.position.distance_squared_to(listener) < b.position.distance_squared_to(listener))
	for index in range(engines.size()):
		var voice: AudioStreamPlayer2D = engines[index]
		if index >= active.size(): voice.stop(); continue
		var actor = active[index]
		var sound = actor.model.audio.get("boost", Catalog.audio.get("boost"))
		if sound == null: continue
		var file: String = sound.get("file", "")
		voice.position = actor.position; voice.volume_db = linear_to_db(float(sound.get("volume", 0.3)))
		if not voice.playing or voice.get_meta("file", "") != file:
			voice.stream = load(file); voice.set_meta("file", file); voice.play()
'''
p.write_text(s,encoding='utf-8')