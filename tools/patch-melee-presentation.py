from pathlib import Path
p=Path('scripts/components/projectile_system.gd');s=p.read_text(encoding='utf-8');a=s.index('\t\tvar components := {}',s.index('func melee'));b=s.index('\t\tvictim.apply_weapon_hit',a)
s=s[:a]+'''		if not weapon.get("special_finisher", false):
			var components := {}
			for kind in weapon.get("damageComponents", {}): components[kind] = float(weapon.damageComponents[kind]) * float(stage.get("strikes", 1))
			payload.damageComponents = components
			payload["damageProfile"] = {"direct": {"dp": float(stage.get("dpDamage", weapon.get("nativePayload", {}).get("DpDamage", 0))) * float(stage.get("strikes", 1))}}
'''+s[b:]
s=s.replace('var reach := maxf(140, float(weapon.get("tuning", {}).get("range", 140)))','var reach := (float(weapon.get("tuning", {}).get("range", 140)) * 1.35 + 32) * 0.9')
s=s.replace('if direction.dot(actor.position.direction_to(victim.position)) < 0.15: continue','if actor.position.distance_to(victim.position) > 81 and direction.dot(actor.position.direction_to(victim.position)) < cos(1.2): continue')
p.write_text(s,encoding='utf-8')
p=Path('scripts/components/weapon_controller.gd');s=p.read_text(encoding='utf-8').replace('float(stage.get("animationDuration", 1.2)) / maxf(0.1, float(stage.get("playbackRate", 1)))','float(stage.get("animationDuration", 1.2))').replace('combo_age >= float(stage.get("comboAcceptStart", 0.5))','combo_age >= float(stage.get("hitEnd", 0.4)) + 0.08')
s=s.replace('weapon_ready[combo_slot] = float(w.get("tuning", {}).get("interval", 0.75))','weapon_ready[combo_slot] = float(w.get("recovery", w.get("tuning", {}).get("interval", 0.75)))')
s+='''
func current_stage() -> Dictionary:
	return special_stage if not special_stage.is_empty() else (weapon(combo_slot).combos[combo] if melee_active() else {})
'''
p.write_text(s,encoding='utf-8')
p=Path('scripts/gm_visual.gd');s=p.read_text(encoding='utf-8').replace('\t\tattack_time += delta * attack_rate','''		attack_time += delta * attack_rate
		if actor != null and actor.arsenal != null and actor.arsenal.melee_active():
			var stage: Dictionary = actor.arsenal.current_stage()
			var age: float = actor.arsenal.combo_age
			var hit_start := float(stage.get("hitStart", 0.2))
			var windup := float(stage.get("sourceWindup", hit_start))
			attack_time = windup * age / maxf(0.001, hit_start) if age < hit_start else windup + (age - hit_start) * float(stage.get("playbackRate", 1))''')
s=s.replace('if attack_time >= float(model.animations.get(attack_clip, {}).get("duration", 0.5)):', 'if attack_time >= float(model.animations.get(attack_clip, {}).get("duration", 0.5)) and not (actor != null and actor.arsenal != null and actor.arsenal.melee_active()):')
s=s.replace('\t\tvar base: Dictionary = model.unit.skeleton.get(layer.bone, {})','''		var active_weapon: Dictionary = model.weapons[clampi(weapon_slot, 0, model.weapons.size() - 1)]
		var texture_key: String = active_weapon.get("attackTextures", {}).get(layer.name, layer.texture) if not attack_clip.is_empty() else str(layer.texture)
		var texture_path: String = model.unit.materials.textures.get(texture_key, "")
		if not texture_path.is_empty() and sprite.texture.resource_path != texture_path: sprite.texture = load(texture_path)
		var base: Dictionary = model.unit.skeleton.get(layer.bone, {})''',1)
s=s.replace('if not attack_clip.is_empty(): vars.weaponDisplayIndex = int(weapon.get("displayIndex", vars.weaponDisplayIndex))','''if not attack_clip.is_empty(): vars.weaponDisplayIndex = int(weapon.get("displayIndex", vars.weaponDisplayIndex))
	if actor != null and actor.arsenal != null and actor.arsenal.melee_active(): vars.weaponDisplayIndex = int(actor.arsenal.current_stage().get("displayIndex", vars.weaponDisplayIndex))''')
p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_world.gd');s=p.read_text(encoding='utf-8').replace('var melee_system\n','var melee_system\nvar blade_trails\n').replace('\tremaining = float(Session.room.get','\tblade_trails = load("res://scripts/components/blade_trails.gd").new(); blade_trails.world = self; add_child(blade_trails)\n\tremaining = float(Session.room.get',1).replace('\tprojectile_system.step(delta)','\tprojectile_system.step(delta)\n\tblade_trails.step(delta)',1);p.write_text(s,encoding='utf-8')
p=Path('scripts/components/blade_trails.gd');s=p.read_text(encoding='utf-8').replace('draw_colored_polygon(points, color)','_quad(points, color)').replace('draw_colored_polygon(inner, Color(1, 1, 1, alpha * 0.5))','_quad(inner, Color(1, 1, 1, alpha * 0.5))');s+='''
func _quad(points: PackedVector2Array, color: Color) -> void:
	draw_primitive(PackedVector2Array([points[0], points[1], points[2]]), PackedColorArray([color, color, color]), PackedVector2Array())
	draw_primitive(PackedVector2Array([points[0], points[2], points[3]]), PackedColorArray([color, color, color]), PackedVector2Array())
''';p.write_text(s,encoding='utf-8')