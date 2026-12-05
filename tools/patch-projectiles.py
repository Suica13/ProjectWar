from pathlib import Path
p=Path('scripts/combat_actor.gd');s=p.read_text(encoding='utf-8').replace('var order_aim := Vector2.RIGHT','var order_aim := Vector2.RIGHT\nvar order_target := Vector2.ZERO');p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_world.gd');s=p.read_text(encoding='utf-8').replace('\tactor.order_fire = command.get', '\tactor.order_target = command.get("target", actor.position + actor.order_aim * 1000)\n\tactor.order_fire = command.get');p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_screen.gd');s=p.read_text(encoding='utf-8').replace('var command := {"move": movement, "aim": aim,','var command := {"move": movement, "aim": aim, "target": world.get_global_mouse_position() if not touch_mode else world.player.position + aim * 1200,');p.write_text(s,encoding='utf-8')
p=Path('scripts/components/battle_ai.gd');s=p.read_text(encoding='utf-8').replace('{"move": move, "aim": aim, "fire":','{"move": move, "aim": aim, "target": target.position if target != null else destination, "fire":');p.write_text(s,encoding='utf-8')
p=Path('scripts/components/weapon_controller.gd');s=p.read_text(encoding='utf-8')
s=s.replace('\t\tshot["charged"] = true','''		var full: Dictionary = w.get("fullCharge", {})
		shot.damage = float(full.get("damage", shot.damage))
		shot.damageComponents = full.get("damageComponents", shot.damageComponents)
		shot.tuning.speed = float(full.get("speed", shot.tuning.speed))
		shot.tuning.lifetime = float(full.get("lifetime", shot.tuning.get("lifetime", 2)))
		shot.projectile.spreadAngle = float(full.get("spread", shot.projectile.get("spreadAngle", 0)))
		if shot.get("heat") is Dictionary: shot.heat.perShot = float(parameters.get("heat2", shot.heat.perShot))
		if full.has("dpDamage"): shot["damageProfile"] = {"direct": {"dp": full.dpDamage}}
		shot["charged"] = true''')
s=s.replace('var burst: Dictionary = w.get("volley", w.get("burst", {"count": 1, "interval": 0}))','var burst: Dictionary = w.get("mortar", w.get("volley", w.get("burst", {"count": 1, "interval": 0})))')
s=s.replace('\tvar shot := w.duplicate(true)','\tfor part in w.get("requiredParts", []):\n\t\tif actor.broken_parts.has(part): return false\n\tvar shot := w.duplicate(true)')
p.write_text(s,encoding='utf-8')
p=Path('scripts/components/projectile_system.gd');s=p.read_text(encoding='utf-8')
s=s.replace('"hp": float(data.get("hp", 1))','"hp": float(data.get("hp", 0))')
s=s.replace('\t\tactive.append(p)','''		var ground: bool = data.get("groundTarget", false) or weapon.has("mortar")
		p["ground"] = ground
		p["start"] = origin
		if ground:
			var target: Vector2 = actor.order_target
			if target == Vector2.ZERO: target = origin + direction * distance
			target = origin + (target - origin).limit_length(float(weapon.get("mortar", {}).get("range", weapon.tuning.get("range", 1500))))
			if weapon.has("mortar"): target += Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * float(weapon.mortar.get("radius", 225))
			p["destination"] = target
			p.life = float(weapon.get("mortar", {}).get("delay", origin.distance_to(target) / maxf(1, speed)))
			p["flight"] = maxf(0.1, p.life)
		active.append(p)''')
s=s.replace('\t\tp.age += delta; p.life -= delta','''		p.age += delta; p.life -= delta
		if p.ground:
			p.position = p.start.lerp(p.destination, clampf(p.age / p.flight, 0, 1))
			if p.life <= 0:
				impact(p, null, p.start)
				active.remove_at(index); pool.append(p)
			continue''')
s=s.replace('\t\tvar victim = null','\t\tvar victim = null\n\t\tp["shield_hit"] = false')
s=s.replace('\t\t\tvar offset: Vector2 = start - candidate.position','''			var shield_fraction: float = shield_ray(candidate, start, end)
			if shield_fraction <= 1 and shield_fraction * travel < best:
				best = shield_fraction * travel; victim = candidate; p.shield_hit = true
			var offset: Vector2 = start - candidate.position''')
s=s.replace('best = distance; victim = candidate','best = distance; victim = candidate; p.shield_hit = false')
s=s.replace('victim.apply_weapon_hit(weapon, source, p.owner)','victim.apply_weapon_hit(weapon, source, p.owner, p.get("shield_hit", false))')
s=s.replace('var radius := float(parameters.get("explosionRadius", 0))','var radius := float(parameters.get("explosionRadius", weapon.get("mortar", {}).get("blastRadius", weapon.get("nativePayload", {}).get("ProjectileExplosionRange", 0))))')
s=s.replace('splash.damageComponents = weapon.get("explosionDamageComponents", {"shell": float(weapon.get("explosionDamage", parameters.get("explosionDamage", 0)))})','''splash.damageComponents = weapon.get("explosionDamageComponents", {"shell": float(weapon.get("explosionDamage", parameters.get("explosionDamage", weapon.get("damage", 0))))})
		splash["damageProfile"] = {"direct": {"dp": weapon.get("explosionDp", weapon.get("damageProfile", {}).get("direct", {}).get("dp", 0))}}''')
s=s.replace('p.direction.angle() + PI / 2 +','p.direction.angle() + PI / 2 +')
s=s.replace('\t\tdraw_set_transform(p.position, p.direction.angle()', '\t\tvar elevation := sin(clampf(float(p.age) / maxf(0.01, float(p.get("flight", 1))), 0, 1) * PI) * (250 if p.weapon.has("mortar") else 100) if p.ground else 0.0\n\t\tdraw_set_transform(p.position - Vector2(0, elevation), p.direction.angle()')
s+='''
func shield_ray(actor, start: Vector2, end: Vector2) -> float:
	if actor.shield_hp <= 0: return INF
	var nearest := INF
	for layer in actor.visual.layers:
		if not layer.get("visibleWhen", {}).get("shieldVisible", false): continue
		var sprite: Sprite2D = actor.visual.sprites[layer.name]
		if not sprite.visible: continue
		var origin: Vector2 = sprite.to_local(start)
		var delta: Vector2 = sprite.to_local(end) - origin
		var dimensions: Dictionary = layer.get("shieldHitbox", {})
		var half := Vector2(float(dimensions.get("width", 14)), float(dimensions.get("length", 62))) / 5.2
		var low := 0.0; var high := 1.0
		for axis in range(2):
			if absf(delta[axis]) < 0.00001:
				if absf(origin[axis]) > half[axis]: low = INF; break
			else:
				var a: float = (-half[axis] - origin[axis]) / delta[axis]
				var b: float = (half[axis] - origin[axis]) / delta[axis]
				low = maxf(low, minf(a, b)); high = minf(high, maxf(a, b))
		if low <= high: nearest = minf(nearest, low)
	return nearest
'''
p.write_text(s,encoding='utf-8')