from pathlib import Path
r=Path('F:/GodotProject/project-war')
p=r/'scripts/combat_actor.gd';s=p.read_text('utf-8').replace('const RADIUS :=','const Entry = preload("res://scripts/components/unit_entry.gd")\nvar entry_remaining := 0.0\nvar elevation := 1.0\nconst RADIUS :=',1)
s=s.replace('death_age = 0; exploded = false; visual.show();','elevation = float(model.unit.get("vehicleController", {}).get("flightHeight", 1)); entry_remaining = 0\n\tdeath_age = 0; exploded = false; visual.show();',1)
s=s.replace('\thealth.step(delta)','''	if entry_remaining > 0:
		var previous := entry_remaining
		entry_remaining = maxf(0, entry_remaining - delta)
		Entry.present(self, Entry.DROP + Entry.SETTLE - entry_remaining, 60)
		if previous > Entry.SETTLE and entry_remaining <= Entry.SETTLE: feedback.emit(self, "landing", {})
		if entry_remaining == 0: Entry.reset(self); invulnerable = 3
		return
	health.step(delta)''',1)
p.write_text(s,'utf-8')
p=r/'scripts/components/unit_abilities.gd';s=p.read_text('utf-8');s=s.replace('actor.visual.position.y = lerpf(actor.visual.position.y, -float(flight.get("height", 30)) * 2.6 if flying else 0, minf(1, delta * 5))','''var vehicle: Dictionary = actor.model.unit.get("vehicleController", {})
	var in_air: bool = flying or vehicle.get("type", "") == "aircraft"
	var height := float(flight.get("height", 30)) if flying else float(vehicle.get("flightHeight", 1))
	actor.elevation = lerpf(actor.elevation, height, minf(1, delta * 5))
	actor.visual.position.y = -actor.elevation
	actor.visual.scale = Vector2.ONE * 2.6 * clampf(1 + (actor.elevation - 1) * 0.008, 0.85, 1.65)
	actor.collision_mask = 2 if in_air or vehicle.get("type", "") == "ship" else 3''')
p.write_text(s,'utf-8')
p=r/'scripts/gm_visual.gd';s=p.read_text('utf-8').replace('return sprites[muzzle.layer].to_global(Vector2(float(point.get("x", 0)), float(point.get("y", 0))))','return sprites[muzzle.layer].to_global(Vector2(float(point.get("x", 0)), float(point.get("y", 0)))) + Vector2(0, actor.elevation if actor != null else 0)')
s=s.replace('return to_global(local)','return to_global(local) + Vector2(0, actor.elevation if actor != null else 0)')
s=s.replace('"onLand": true,','"onLand": actor == null or actor.elevation <= 1.1,')
p.write_text(s,'utf-8')
p=r/'scripts/components/combat_effects.gd';s=p.read_text('utf-8').replace('actor.visual.muzzle_position(slot), actor.facing','actor.visual.muzzle_position(slot) - Vector2(0, actor.elevation), actor.facing').replace('flame.position, flame.owner.facing','flame.position - Vector2(0, flame.owner.elevation), flame.owner.facing');p.write_text(s,'utf-8')
p=r/'scripts/components/projectile_system.gd';s=p.read_text('utf-8').replace('"trail_clock": 0.0, "hp":','"elevation": actor.elevation, "initial_elevation": actor.elevation, "trail_clock": 0.0, "hp":')
s=s.replace('data.get("groundTarget", false) or weapon.has("mortar")','data.get("groundTarget", false) or weapon.has("mortar") or weapon.has("airBomb")')
s=s.replace('\t\tactive.append(p)','''		if weapon.has("airBomb"):
			var height := maxf(0, actor.elevation - 3)
			var gravity := float(weapon.airBomb.get("gravity", 50))
			p.flight = maxf(0.01, sqrt(2 * height / gravity)); p.life = p.flight
			p.destination = origin + actor.velocity * p.flight; p["bomb_height"] = height
		active.append(p)''',1)
s=s.replace('p.position = p.start.lerp(p.destination, clampf(p.age / p.flight, 0, 1))','''p.position = p.start.lerp(p.destination, clampf(p.age / p.flight, 0, 1))
			if weapon.has("airBomb"): p.elevation = maxf(0, float(p.bomb_height) - 0.5 * float(weapon.airBomb.get("gravity", 50)) * p.age * p.age)''')
s=s.replace('\t\tvar start: Vector2 = p.position','\t\tp.elevation = lerpf(float(p.initial_elevation), 1, minf(1, p.age / maxf(0.2, minf(1, float(weapon.tuning.get("range", 1500)) / maxf(1, p.speed)))))\n\t\tvar start: Vector2 = p.position',1)
s=s.replace('var elevation := sin(', 'var elevation := float(p.elevation) + (sin(').replace('if p.ground else 0.0\n', 'if p.ground and not p.weapon.has("airBomb") else 0.0)\n')
s=s.replace('sprite.to_local(start)','sprite.to_local(start - Vector2(0, actor.elevation))').replace('sprite.to_local(end)','sprite.to_local(end - Vector2(0, actor.elevation))')
p.write_text(s,'utf-8')
p=r/'scripts/battle_world.gd';s=p.read_text('utf-8').replace('actor.configure(formation.slots[next])','actor.configure(formation.slots[next])\n\t\t\t\tactor.entry_remaining = actor.Entry.DROP + actor.Entry.SETTLE');p.write_text(s,'utf-8')
p=r/'scripts/battle_screen.gd';s=p.read_text('utf-8').replace('var first_deployment := true','var first_deployment := true\nvar entry_landed := false')
s=s.replace('hud.get_node("ScreenEffects").world = world','hud.get_node("ScreenEffects").world = world; hud.get_node("ScreenEffects").screen = self')
s=s.replace('hud.get_node("Notice").text = "作战开始" if intro_remaining < 2.5 else "降下准备"','''hud.get_node("Notice").text = "作战开始" if intro_remaining < 2.5 else "降下准备"
		var age := 6.5 - intro_remaining - 1.0
		for actor in world.actors: actor.Entry.present(actor, age, 90)
		if not entry_landed and age >= world.player.Entry.DROP:
			entry_landed = true
			for actor in world.actors: actor.feedback.emit(actor, "landing", {})''')
s=s.replace('world.player.invulnerable = 3.0','world.player.invulnerable = 3.0\n\t\t\tfor actor in world.actors: actor.Entry.reset(actor)',1)
s=s.replace('intro_remaining = 6.5 if first_deployment else 0.0','intro_remaining = 6.5 if first_deployment else 0.0\n\tentry_landed = false\n\tif not first_deployment: world.player.entry_remaining = world.player.Entry.DROP + world.player.Entry.SETTLE')
p.write_text(s,'utf-8')
p=r/'scripts/ui/screen_effects.gd';s=p.read_text('utf-8').replace('var world','var screen\nvar world',1).replace('\tvar actor = world.player','\tif screen != null and screen.intro_remaining > 5.5:\n\t\tdraw_rect(Rect2(Vector2.ZERO, size), Color.BLACK); return\n\tvar actor = world.player',1);p.write_text(s,'utf-8')
p=r/'tests/audio_native.gd';s=p.read_text('utf-8').replace('var passed :=','var passed: bool =');p.write_text(s,'utf-8')