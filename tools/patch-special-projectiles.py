from pathlib import Path
root=Path('F:/GodotProject/project-war')
p=root/'scripts/components/weapon_controller.gd';s=p.read_text('utf-8').replace('var actor\n','var actor\nvar lock_targets: Array = []\nvar lock_progress: Array = []\n')
s=s.replace('jobs.clear(); special_stage', 'lock_targets.resize(count); lock_targets.fill(null); lock_progress.resize(count); lock_progress.fill(0.0)\n\tjobs.clear(); special_stage')
s=s.replace('charge = 0; charge_slot = -1\n\tactor.feedback','charge = 0; charge_slot = -1\n\tlock_targets[index] = null; lock_progress[index] = 0.0\n\tactor.feedback')
s=s.replace('func step(delta: float) -> void:\n','func step(delta: float) -> void:\n\t_update_lock(actor.slot, delta)\n\tif actor.secondary_slot >= 0: _update_lock(actor.secondary_slot, delta)\n')
s=s.replace('actor.fired.emit(actor, origin, Vector2.from_angle(angle), payload)','payload["runtime_slot"] = index\n\tactor.fired.emit(actor, origin, Vector2.from_angle(angle), payload)')
s+='''
func _update_lock(index: int, delta: float) -> void:
	var w := weapon(index)
	var duration := float(w.get("lockSeconds", 0))
	if duration <= 0: return
	if actor.guarding or actor.stun_remaining > 0 or reloads[index] > 0 or weapon_ready[index] > 0:
		lock_targets[index] = null; lock_progress[index] = 0.0; return
	var world = actor.get_parent()
	if not "spatial" in world: return
	var point: Vector2 = actor.order_target
	var radius := 110.0 / maxf(0.1, actor.order_zoom)
	var best := INF
	var target = null
	for other in world.spatial.nearby(point, radius):
		if other.team == actor.team: continue
		if not actor.is_player and actor.position.distance_to(other.position) > float(w.tuning.get("range", 1500)): continue
		if not world.line_clear(actor.position, other.position): continue
		var distance: float = point.distance_squared_to(other.position)
		if distance < best: target = other; best = distance
	if target != lock_targets[index]: lock_progress[index] = 0.0
	lock_targets[index] = target
	if target == null: lock_progress[index] = 0.0; return
	var previous := float(lock_progress[index])
	lock_progress[index] = minf(1, previous + delta / duration)
	if previous < 1 and lock_progress[index] >= 1: actor.feedback.emit(actor, "missileLockReady", {})

func guided_target(index: int):
	if index < 0 or index >= lock_progress.size() or lock_progress[index] < 1: return null
	return lock_targets[index]
''';p.write_text(s,'utf-8')
p=root/'scripts/combat_actor.gd';s=p.read_text('utf-8').replace('var order_target := Vector2.ZERO','var order_target := Vector2.ZERO\nvar order_zoom := 0.5');p.write_text(s,'utf-8')
p=root/'scripts/battle_world.gd';s=p.read_text('utf-8').replace('actor.order_fire = command.get','actor.order_zoom = clampf(float(command.get("aim_zoom", 0.5)), 0.1, 3)\n\tactor.order_fire = command.get');p.write_text(s,'utf-8')
p=root/'scripts/battle_screen.gd';s=p.read_text('utf-8').replace('"target": _aim_world_position() if not touch_mode else world.player.position + aim * 1200,','"target": lock_target.position if is_instance_valid(lock_target) else (_aim_world_position() if not touch_mode else world.player.position + aim * 1200), "aim_zoom": zoom_level,')
needle='\tif not touch_mode:\n\t\treturn\n\tvar labels :='
s=s.replace(needle,'''	for index in [world.player.slot, world.player.secondary_slot]:
		if index < 0: continue
		var target = world.player.arsenal.lock_targets[index]
		if not is_instance_valid(target): continue
		var progress := float(world.player.arsenal.lock_progress[index])
		var point: Vector2 = (world.get_global_transform_with_canvas() * target.position) * view_shrink
		hud.draw_arc(point, 36, -PI / 2, -PI / 2 + TAU * progress, 48, Color("ff705e") if progress >= 1 else Color("ffdc7b"), 3)
		hud.draw_string(font, point + Vector2(-30, -44), "LOCK" if progress >= 1 else "%d%%" % int(progress * 100), HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
	if not touch_mode:
		return
	var labels :=''',1);p.write_text(s,'utf-8')
p=root/'scripts/components/projectile_system.gd';s=p.read_text('utf-8').replace('var trails: Array = []','var trails: Array = []\nvar flames: Array = []')
s=s.replace('\tif active.size() >= LIMIT', '''	if weapon.has("flame"):
		flames.append({"owner": actor, "weapon": weapon, "age": 0.0, "pulses": 0, "hits": {}, "position": origin, "direction": direction, "fx": 0.0})
		GameAudio.play_at(weapon.get("sound", ""), origin, world.player.position)
		return
	if active.size() >= LIMIT''',1)
s=s.replace('"target": find_target(actor, origin, direction)', '"target": actor.arsenal.guided_target(int(weapon.get("runtime_slot", -1))) if float(data.get("trackingSeconds", 0)) > 0 else null')
s=s.replace('\t_intercept(delta)','\t_step_flames(delta)\n\t_intercept(delta)',1)
s+='''
func _step_flames(delta: float) -> void:
	for index in range(flames.size() - 1, -1, -1):
		var flame: Dictionary = flames[index]
		var actor = flame.owner
		var w: Dictionary = flame.weapon
		var spec: Dictionary = w.flame
		if actor.hp <= 0 or actor.stun_remaining > 0 or actor.guarding or flame.age >= float(spec.duration):
			flames.remove_at(index); continue
		flame.age += delta; flame.fx -= delta
		flame.position = actor.visual.muzzle_position(int(w.get("runtime_slot", actor.slot)), 0)
		flame.direction = Vector2.from_angle(actor.facing)
		if flame.fx <= 0:
			world.asset_effect(str(spec.effect), flame.position, actor.facing)
			flame.fx = 0.2
		var count := mini(int(spec.pulses), ceili(float(flame.age) / (float(spec.duration) / float(spec.pulses))))
		while flame.pulses < count:
			flame.pulses += 1
			for target in world.spatial.nearby(flame.position, float(spec.range) + 25):
				if target.team == actor.team: continue
				var offset: Vector2 = target.position - flame.position
				if absf(wrapf(offset.angle() - actor.facing, -PI, PI)) > float(spec.halfAngle) + atan2(25, maxf(1, offset.length())): continue
				if not world.line_clear(flame.position, target.position): continue
				var modifier := float(w.nativePayload.get("ProjectileAttackTimesDamageModifier", 0.5)) if flame.hits.has(target.actor_id) else 1.0
				flame.hits[target.actor_id] = true
				var payload := w.duplicate()
				payload["areaDamage"] = true
				var components := {}
				for kind in w.damageComponents: components[kind] = float(w.damageComponents[kind]) * modifier
				payload.damageComponents = components
				target.apply_weapon_hit(payload, flame.position, actor)
			for building in world.city.buildings.values():
				if building.hp <= 0: continue
				var point: Vector2 = Vector2(flame.position).clamp(building.wall.position, building.wall.end)
				var offset: Vector2 = point - flame.position
				if offset.length() <= float(spec.range) and absf(wrapf(offset.angle() - actor.facing, -PI, PI)) <= float(spec.halfAngle): world.city.damage_building(building.body, w)
''';p.write_text(s,'utf-8')