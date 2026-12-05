from pathlib import Path
r=Path('F:/GodotProject/project-war')
p=r/'scripts/components/battle_ai.gd';s=p.read_text('utf-8').replace('var formation_choices: Dictionary = {}','var formation_choices: Dictionary = {}\nvar projectile_cells: Dictionary = {}\nvar target_pressure: Dictionary = {}')
s=s.replace('var score: float = actor.position.distance_squared_to(enemy.position) * (0.7 + enemy.hp / maxf(1, enemy.attributes.hp))','var score: float = actor.position.distance_squared_to(enemy.position) * (0.7 + enemy.hp / maxf(1, enemy.attributes.hp)) * (1 + 0.12 * int(target_pressure.get(enemy.actor_id, 0)))')
s=s.replace('if not available: continue','if not available or w.get("energyMode", "") not in ["heat", "magazine", "none"] and actor.energy < float(w.get("energyCost", 0)): continue',1)
s=s.replace('\tvar separation := Vector2.ZERO','''	var danger := avoid_projectiles(actor)
	if danger.length_squared() > 0.01 and not retreat:
		move = (move + danger * 1.5).limit_length()
		if actor.shield_hp > 0 and move.length_squared() < 0.1: guard = true
	var separation := Vector2.ZERO''',1)
s=s.replace('(retreat or distance > 700)', '(retreat or distance > 700 or danger.length_squared() > 0.1)')
s+='''
func prepare() -> void:
	projectile_cells.clear(); target_pressure.clear()
	for state in memory.values():
		var target = state.get("target")
		if is_instance_valid(target) and target.hp > 0: target_pressure[target.actor_id] = int(target_pressure.get(target.actor_id, 0)) + 1
	for projectile in world.projectiles:
		if projectile.life <= 0: continue
		var future: Vector2 = projectile.position + projectile.direction * projectile.speed * 0.45
		var first := Vector2i((Vector2(projectile.position).min(future) - Vector2.ONE * 100) / 320)
		var last := Vector2i((Vector2(projectile.position).max(future) + Vector2.ONE * 100) / 320)
		for x in range(first.x, last.x + 1):
			for y in range(first.y, last.y + 1):
				var cell := Vector2i(x, y)
				if not projectile_cells.has(cell): projectile_cells[cell] = []
				projectile_cells[cell].append(projectile)

func avoid_projectiles(actor) -> Vector2:
	var result := Vector2.ZERO
	for projectile in projectile_cells.get(Vector2i(actor.position / 320), []):
		if projectile.owner.team == actor.team: continue
		if projectile.ground:
			var offset: Vector2 = actor.position - projectile.destination
			var radius := float(projectile.weapon.get("mortar", {}).get("blastRadius", 150)) + 60
			if offset.length() < radius and projectile.life < 1.2: result += offset.normalized() * (1 - offset.length() / radius)
			continue
		var offset: Vector2 = actor.position - projectile.position
		var speed: Vector2 = projectile.direction * projectile.speed - actor.velocity
		var time := clampf(offset.dot(speed) / maxf(1, speed.length_squared()), 0, 0.45)
		var miss: Vector2 = offset - speed * time
		if miss.length_squared() > 8100: continue
		var side: Vector2 = projectile.direction.orthogonal()
		if side.dot(offset) < 0: side = -side
		result += side * (1 - miss.length() / 90) * (1 - time)
	return result.limit_length()
''';p.write_text(s,'utf-8')
p=r/'scripts/battle_world.gd';s=p.read_text('utf-8').replace('\tpath_budget = PATHS_PER_TICK\n\tfor unused', '\tpath_budget = PATHS_PER_TICK\n\tif ai_enabled: ai.prepare()\n\tfor unused',1);p.write_text(s,'utf-8')
for file in ['catalog_smoke.gd','weapon_smoke.gd']:
 p=r/'tests'/file;s=p.read_text('utf-8').replace('\t\tfor kit in entry.kits:', '''		var kits: Array = entry.kits.duplicate()
		for kit in entry.get("ai_kits", []):
			if not kits.any(func(item): return item.id == kit.id): kits.append(kit)
		for kit in kits:''');p.write_text(s,'utf-8')