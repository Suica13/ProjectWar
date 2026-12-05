from pathlib import Path
p=Path('scripts/combat_actor.gd');s=p.read_text(encoding='utf-8').replace('var guarding := false','var clash: Dictionary = {}\nvar clash_ready := 0.0\nvar knockback := Vector2.ZERO\nvar guarding := false')
s=s.replace('\tbroken_parts.clear(); turret_angles.clear()','\tbroken_parts.clear(); turret_angles.clear(); clash.clear(); knockback = Vector2.ZERO; clash_ready = 0')
s=s.replace('\thealth.step(delta)\n\tif hp <= 0: return','\thealth.step(delta)\n\tif hp <= 0: return\n\tif not clash.is_empty(): return')
p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_world.gd');s=p.read_text(encoding='utf-8').replace('var ai\n','var ai\nvar melee_system\n')
s=s.replace('\tprojectiles = projectile_system.active','\tprojectiles = projectile_system.active\n\tmelee_system = load("res://scripts/components/melee_interactions.gd").new(); melee_system.world = self; add_child(melee_system)')
s=s.replace('\tprojectile_system.step(delta)','\tmelee_system.step(delta)\n\tprojectile_system.step(delta)',1);p.write_text(s,encoding='utf-8')
p=Path('scripts/components/projectile_system.gd');s=p.read_text(encoding='utf-8').replace('\t\tif hit_ids.size() >= int(stage.get("maxTargets", 2)): break','''		if hit_ids.size() >= int(stage.get("maxTargets", 2)): break
		if not weapon.get("special_finisher", false):
			if world.melee_system.try_counter(victim, actor): return
			if world.melee_system.try_clash(actor, victim): return''')
s=s.replace('if not components.is_empty(): payload.damageComponents = components','if not components.is_empty() and not weapon.get("special_finisher", false): payload.damageComponents = components\n\t\tif stage.has("dpDamage") and not weapon.get("special_finisher", false): payload["damageProfile"] = {"direct": {"dp": stage.dpDamage}}')
p.write_text(s,encoding='utf-8')
p=Path('scripts/components/weapon_controller.gd');s=p.read_text(encoding='utf-8').replace('var serial := 0','var serial := 0\nvar special_stage: Dictionary = {}\nvar counter_stance := false')
s=s.replace('jobs.clear(); combo = -1; charge = 0;', 'jobs.clear(); special_stage.clear(); counter_stance = false; combo = -1; charge = 0;',1)
s=s.replace('\tactor.slot = index','\tcounter_stance = false\n\tactor.slot = index',1)
s=s.replace('\t\tjobs.clear(); combo = -1; charge_slot = -1; charge = 0','\t\tjobs.clear(); combo = -1; charge_slot = -1; charge = 0; special_stage.clear(); counter_stance = false')
s=s.replace('\tif not w.get("combos", []).is_empty():','\tif w.get("counter", {}).get("enabled", false) and w.get("counter", {}).get("active", false):\n\t\tcounter_stance = true; actor.visual.state_clip = "Common_Guard_A_L"; return true\n\tif not w.get("combos", []).is_empty():',1)
s=s.replace('\tvar w := weapon(index)\n\tcombo = number;', '\tvar w := weapon(index)\n\tspecial_stage.clear()\n\tcombo = number;',1)
s=s.replace('var stage: Dictionary = w.combos[combo]','var stage: Dictionary = special_stage if not special_stage.is_empty() else w.combos[combo]')
s=s.replace('if combo_buffered and combo + 1 < w.combos.size()', 'if special_stage.is_empty() and combo_buffered and combo + 1 < w.combos.size()')
s=s.replace('\t\tcombo = -1\n\t\tactor.visual.attack_rate = 1','\t\tcombo = -1\n\t\tspecial_stage.clear()\n\t\tactor.visual.attack_rate = 1')
s+='''
func begin_special(index: int, stage: Dictionary, target, damage_multiplier: float, dp_multiplier: float) -> void:
	combo = 0; combo_slot = index; combo_age = 0; combo_buffered = false; serial += 1
	special_stage = stage; counter_stance = false
	var source: Dictionary = weapon(index)
	for raw in actor.model.main_slots:
		if weapon(int(raw)).get("type", "") == "melee": source = weapon(int(raw)); break
	melee_payload = weapon(index).duplicate(true)
	melee_payload["melee_stage"] = stage; melee_payload["hit_ids"] = {}; melee_payload["special_finisher"] = true
	var components := {}
	for key in source.get("damageComponents", {}): components[key] = float(source.damageComponents[key]) * damage_multiplier
	melee_payload.damageComponents = components
	melee_payload["damageProfile"] = {"direct": {"dp": float(source.get("nativePayload", {}).get("DpDamage", 0)) * dp_multiplier}}
	actor.visual.attack_rate = float(stage.get("playbackRate", 1)); actor.visual.play_attack(str(stage.get("clip", "Common_Melee_F")))
	actor.feedback.emit(actor, "meleeSwing", {"effects": stage.get("swingEffects", []), "weapon": source})

func lunge_velocity() -> Vector2:
	if not melee_active(): return Vector2.ZERO
	var stage: Dictionary = special_stage if not special_stage.is_empty() else weapon(combo_slot).combos[combo]
	var start := float(stage.get("additionalMovementStart", 0))
	var end := float(stage.get("additionalMovementEnd", 0))
	if combo_age < start or combo_age >= end or end <= start: return Vector2.ZERO
	var distance := float(stage.get("additionalMovementBaseDistance", 0)) * 26
	return Vector2.from_angle(actor.facing + deg_to_rad(float(stage.get("additionalMovementDirection", 0)))) * distance / (end - start)
'''
p.write_text(s,encoding='utf-8')
p=Path('scripts/components/unit_motor.gd');s=p.read_text(encoding='utf-8').replace('\tif actor.stun_remaining > 0: target_velocity = Vector2.ZERO','\tif actor.arsenal.melee_active(): target_velocity += actor.arsenal.lunge_velocity()\n\tif actor.stun_remaining > 0: target_velocity = Vector2.ZERO')
s=s.replace('\tactor.move_and_slide()','\tif actor.knockback.length_squared() > 1:\n\t\tactor.velocity = actor.knockback; actor.knockback = actor.knockback.move_toward(Vector2.ZERO, 525 * delta)\n\tactor.move_and_slide()',1);p.write_text(s,encoding='utf-8')