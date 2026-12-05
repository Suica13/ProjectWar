from pathlib import Path
r=Path('F:/GodotProject/project-war')
p=r/'scripts/components/weapon_controller.gd';s=p.read_text('utf-8').replace('var lock_progress: Array = []','var lock_progress: Array = []\nvar switch_remaining := 0.0')
s=s.replace('lock_targets.resize(count);','switch_remaining = 0\n\tlock_targets.resize(count);',1)
s=s.replace('weapon_ready[index] = maxf(weapon_ready[index], float(weapon(index).get("tuning", {}).get("switchTime", 0.2)))','switch_remaining = float(weapon(index).get("tuning", {}).get("switchTime", 0.2))\n\tweapon_ready[index] = maxf(weapon_ready[index], switch_remaining)')
s=s.replace('func step(delta: float) -> void:\n','func step(delta: float) -> void:\n\tswitch_remaining = maxf(0, switch_remaining - delta)\n',1)
s=s.replace('or reloads[index] > 0 or weapon_ready[index] > 0:\n\t\tlock_targets','or reloads[index] > 0 or index == actor.slot and switch_remaining > 0:\n\t\tlock_targets')
s=s.replace('var shot := w.duplicate(true)','var shot := w.duplicate(true)\n\tshot["guidance_target"] = guided_target(index)')
s=s.replace('func _emit(index: int, payload: Dictionary) -> void:\n\tif actor.hp <= 0 or actor.guarding: return','func _emit(index: int, payload: Dictionary) -> void:\n\tif actor.hp <= 0 or actor.guarding: return\n\tactor.invulnerable = 0')
s=s.replace('func _begin_melee(index: int, number: int) -> void:\n','func _begin_melee(index: int, number: int) -> void:\n\tactor.invulnerable = 0\n')
p.write_text(s,'utf-8')
p=r/'scripts/components/battle_ai.gd';s=p.read_text('utf-8').replace('if actor.arsenal.charge >=','if float(weapon.get("lockSeconds", 0)) > 0: fire = fire and actor.arsenal.lock_progress[selected] >= 1\n\t\tif actor.arsenal.charge >=',1)
p.write_text(s,'utf-8')
p=r/'scripts/components/projectile_system.gd';s=p.read_text('utf-8').replace('actor.arsenal.guided_target(int(weapon.get("runtime_slot", -1))) if float(data.get("trackingSeconds", 0)) > 0 else null','weapon.get("guidance_target", actor.arsenal.guided_target(int(weapon.get("runtime_slot", -1)))) if float(data.get("trackingSeconds", 0)) > 0 else null')
s=s.replace('var lifetime := float(weapon.get("tuning", {}).get("lifetime", 2))\n\t\tvar distance := speed * lifetime if weapon.get("explicitLifetime", false) else float(weapon.get("tuning", {}).get("range", speed * lifetime))','''var lifetime := float(weapon.get("tuning", {}).get("lifetime", float(weapon.tuning.get("range", 1500)) / maxf(1, speed)))
		if not weapon.get("explicitLifetime", false) and not weapon.get("charged", false): lifetime *= (1.0 if data.has("tether") or weapon.id == "ZN_MS_09_ChestBeam" else 1.25) * (1.25 if weapon.get("category", "") == "cannon" else 1.0)
		var distance := speed * lifetime
		speed *= 1 + rng.randf_range(-1, 1) * float(data.get("speedVariation", 0))''')
a=s.index('\tvar parameters: Dictionary = weapon.get("parameters", {})',s.index('func impact'));b=s.index('\n\tworld.asset_effect',a)
s=s[:a]+'''	var native: Dictionary = weapon.get("nativePayload", {})
	var inner := float(native.get("ProjectileExplosionRange", 0)) * 2.6
	var outer := maxf(inner, float(native.get("ProjectileBlastRange", 0)) * 2.6)
	if outer > 0:
		var splash := weapon.duplicate()
		splash["areaDamage"] = true
		splash.damageComponents = weapon.get("explosionDamageComponents", weapon.get("damageComponents", {}))
		var dp := float(weapon.get("explosionDp", native.get("DpDamage", 0)))
		for building in world.city.buildings.values():
			if building.hp <= 0 or building.body == p.get("direct_building") and not weapon.has("explosionDamage"): continue
			var nearest: Vector2 = Vector2(p.position).clamp(building.wall.position, building.wall.end)
			var distance: float = nearest.distance_to(p.position)
			if distance > outer: continue
			world.city.damage_building(building.body, scaled_splash(splash, 1.0 if distance <= inner else float(native.get("ProjectileBlastDamageModifier", 0.2)), dp), p.owner)
		for other in world.spatial.nearby(p.position, outer):
			if other.team == p.owner.team or other == victim and not weapon.has("explosionDamage"): continue
			var factor := 1.0 if other.position.distance_to(p.position) <= inner else float(native.get("ProjectileBlastDamageModifier", 0.2))
			other.apply_weapon_hit(scaled_splash(splash, factor, dp), p.position, p.owner)'''+s[b:]
s=s.replace('if not terrain.is_empty() and victim == null: world.city.damage_building(terrain.collider, weapon, p.owner)','if not terrain.is_empty() and victim == null:\n\t\t\t\tp["direct_building"] = terrain.collider\n\t\t\t\tworld.city.damage_building(terrain.collider, weapon, p.owner)')
s+='''
func scaled_splash(weapon: Dictionary, factor: float, dp: float) -> Dictionary:
	var result := weapon.duplicate()
	var components := {}
	for kind in weapon.damageComponents: components[kind] = float(weapon.damageComponents[kind]) * factor
	result.damageComponents = components
	result["damageProfile"] = {"direct": {"dp": dp * factor}}
	return result
''';p.write_text(s,'utf-8')
p=r/'scripts/ui/unit_preview.gd';s=p.read_text('utf-8').replace('var viewport: SubViewport','var background: Texture2D\nvar viewport: SubViewport')
s=s.replace('\tvisual.model = Session.model(config if not config.is_empty() else Session.default_config())','\tvisual.model = Session.model(config if not config.is_empty() else Session.default_config())\n\tbackground = load(Catalog.ui["warehouse-ship-topdown.webp" if visual.model.unit.get("vehicleController", {}).get("type", "") == "ship" else "warehouse-unit-topdown.webp"])')
s=s.replace('\t\tvisual.model = Session.model(config)','\t\tvisual.model = Session.model(config)\n\t\tbackground = load(Catalog.ui["warehouse-ship-topdown.webp" if visual.model.unit.get("vehicleController", {}).get("type", "") == "ship" else "warehouse-unit-topdown.webp"])')
s=s.replace('\tviewport.render_target_update_mode = SubViewport.UPDATE_ONCE\n\nfunc configure','\tviewport.render_target_update_mode = SubViewport.UPDATE_ONCE\n\tqueue_redraw()\n\nfunc configure')
s=s.replace('\tviewport.render_target_update_mode = SubViewport.UPDATE_ONCE\n', '\tviewport.render_target_update_mode = SubViewport.UPDATE_ONCE\n\tqueue_redraw()\n')
s+='''
func _draw() -> void:
	if background == null or visual == null: return
	draw_texture_rect(background, Rect2(Vector2.ZERO, size), false, Color(0.75, 0.8, 0.85))
	var font := ThemeDB.fallback_font
	var faction := "EFSF" if "EFSF" in visual.model.unit.tags else "ZEON"
	for pair in [[faction, 6], ["UC 0079 T1", 28]]:
		var point := Vector2(6, int(pair[1]))
		draw_rect(Rect2(point, Vector2(90, 21)), Color(0.03, 0.1, 0.15, 0.85))
		draw_string(font, point + Vector2(5, 16), str(pair[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("b6e6fc"))
''';p.write_text(s,'utf-8')