from pathlib import Path
p=Path('scripts/battle_world.gd');s=p.read_text(encoding='utf-8');a=s.index('\tfor index in range(12):');b=s.index('\tspatial.rebuild',a);s=s[:a]+s[b:]
s=s.replace('var objective_clock := 0.0','var objective_clock := 0.0\nvar supply_idle: Dictionary = {}')
a=s.index('func asset_effect(');b=s.index('func _feedback(',a)
s=s[:a]+'''func asset_effect(id: String, point: Vector2, angle: float = 0.0) -> void:
	if not Catalog.effects.has(id): return
	var data: Dictionary = Catalog.effects[id]
	for sound in data.get("sounds", []): GameAudio.play_at(sound, point, player.position)
	if not Session.settings.particles or effects.size() >= 256: return
	if point.distance_squared_to(camera.position) > 4000000: return
	var duration := float(data.get("duration", (float(data.get("endFrame", 0)) - float(data.get("startFrame", 0)) + 1) / maxf(1, float(data.get("fps", 1)))))
	effects.append({"asset": id, "position": point, "angle": angle, "life": duration, "duration": duration})

func _draw() -> void:
	for effect in effects:
		if not effect.has("asset"): continue
		var data: Dictionary = Catalog.effects[effect.asset]
		if str(data.get("texture", "")).is_empty(): continue
		var tex := texture(data.texture)
		var age: float = effect.duration - effect.life
		var frame := mini(int(data.get("endFrame", 0)), int(data.get("startFrame", 0)) + int(age * float(data.get("fps", 1))))
		var cell := Vector2(tex.get_width() / maxi(1, int(data.get("frames", 1))), tex.get_height())
		var dimensions := cell * lerpf(float(data.get("scaleFrom", 1)), float(data.get("scaleTo", 1)), age / maxf(0.01, effect.duration)) * 2.6
		var offset := Vector2(float(data.get("offset", {}).get("x", 0)), float(data.get("offset", {}).get("y", 0))) * 2.6
		draw_set_transform(effect.position + offset.rotated(effect.angle) + Vector2.from_angle(effect.angle) * float(data.get("drift", 0)) * age, effect.angle + deg_to_rad(float(data.get("rotation", 0))))
		draw_texture_rect_region(tex, Rect2(-dimensions / 2, dimensions), Rect2(Vector2(frame * cell.x, 0), cell), Color(1, 1, 1, float(data.get("alpha", 1))))
	draw_set_transform(Vector2.ZERO)

'''+s[b:]
a=s.index('\tfor base in Session.city.bases:',s.index('func _step_objectives'))
s=s[:a]+'''	for actor in actors:
		var in_base := false
		for base in Session.city.bases:
			if actor.team == int(base.owner) and actor.position.distance_squared_to(Vector2(base.x, base.y)) < 260 * 260: in_base = true; break
		var idle: bool = in_base and actor.hp > 0 and actor.order_move.length_squared() < 0.0001 and not actor.order_fire and not actor.order_secondary and not actor.boosting and not actor.arsenal.attacking()
		var previous := float(supply_idle.get(actor.actor_id, 0))
		supply_idle[actor.actor_id] = previous + delta if idle else 0.0
		var active := maxf(0, float(supply_idle[actor.actor_id]) - 3) - maxf(0, previous - 3) if idle else 0.0
		if active > 0:
			actor.hp = minf(actor.attributes.hp, actor.hp + actor.attributes.hp * 0.05 * active)
			actor.energy = minf(actor.attributes.en, actor.energy + actor.attributes.en * 0.1 * active)
	city.queue_redraw()
'''
p.write_text(s,encoding='utf-8')
p=Path('scripts/components/unit_motor.gd');s=p.read_text(encoding='utf-8');s=s.replace('actor.boost_heat - recovery * delta','actor.boost_heat - recovery * delta * (0.25 if actor.burn_remaining > 0 else 1.0)');p.write_text(s,encoding='utf-8')
p=Path('scripts/menu.gd');s=p.read_text(encoding='utf-8').replace('\ttheme = ui_theme','''	var track := StyleBoxFlat.new(); track.bg_color = Color(0.02, 0.04, 0.06, 0.85)
	var fill := StyleBoxFlat.new(); fill.bg_color = Color.WHITE
	ui_theme.set_stylebox("background", "ProgressBar", track)
	ui_theme.set_stylebox("fill", "ProgressBar", fill)
	theme = ui_theme''');p.write_text(s,encoding='utf-8')