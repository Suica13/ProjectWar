extends Node
var actor: WarCombatActor
var dp_delay := 0.0
var burn_tick := 0.0
var protection := 0.0
var knocked_down := false
var burn_weapon: Dictionary = {}
var burn_owner
const Field = preload("res://scripts/components/i_field.gd")
var field: Field

func reset_field() -> void:
	var unit: Dictionary = actor.model.unit
	var spec: Dictionary = unit.stats.get("iField",{}) if unit.id=="RX_78GP03D" else {}
	if float(spec.get("capacity",0)) <= 0:
		if field != null:
			field.detach()
			field.queue_free()
			field = null
		return
	if field == null:
		field = Field.new()
		actor.add_child(field)
	field.initialize(actor,spec)

func step(delta: float) -> void:
	if field != null and actor.hp > 0: field.recover(delta)
	if actor.stun_remaining <= 0 and protection <= 0 and dp_delay <= 0 and actor.dp <= 0 and actor.burn_remaining <= 0: return
	var was_stunned: bool = actor.stun_remaining > 0
	protection = maxf(0, protection - delta)
	actor.stun_remaining = maxf(0, actor.stun_remaining - delta)
	if was_stunned and actor.stun_remaining == 0 and knocked_down:
		protection = float(actor.model.unit.get("duel", {}).get("staggerRecoveryProtectionDuration", 3)); knocked_down = false; actor.dp = 0
	var burning_time := minf(actor.burn_remaining, delta)
	actor.burn_remaining = maxf(0, actor.burn_remaining - delta)
	dp_delay = maxf(0, dp_delay - delta)
	var duel: Dictionary = actor.model.unit.get("duel", {})
	if dp_delay == 0 and actor.stun_remaining <= 0: actor.dp = maxf(0, actor.dp - float(duel.get("dpRecoverySpeed", 500)) * delta)
	if was_stunned and actor.stun_remaining == 0:
		actor.dp = 0; dp_delay = 0; knocked_down = false
		actor.visual.state_clip = ""
	if burning_time > 0 and actor.hp > 0 and actor.get_parent().is_authority:
		burn_tick += burning_time
		if burn_tick >= 0.25 or actor.burn_remaining == 0:
			if actor.repairing_at_depot(): actor.cancel_emergency_return()
			var damage := minf(actor.hp, 200.0 * burn_tick)
			actor.hp -= damage
			burn_tick = 0
			if not is_instance_valid(burn_owner): burn_owner = null
			if burn_owner != null and actor.get_parent().has_method("record_damage"):
				actor.get_parent().record_damage(actor, burn_owner, damage, str(burn_weapon.get("category","")), burn_weapon)
			actor.feedback.emit(actor, "burn", {})
			if actor.hp == 0: actor.defeat_weapon = burn_weapon.duplicate(); actor.die(burn_owner)

func ignite(seconds: float, attacker, weapon: Dictionary) -> void:
	if seconds <= 0 or actor.hp <= 0 or actor.invulnerable > 0: return
	if actor.burn_remaining <= 0: burn_tick = 0
	if seconds < actor.burn_remaining: return
	actor.burn_remaining = seconds
	burn_owner = attacker
	burn_weapon = weapon_identity(weapon)

func apply(weapon: Dictionary, source: Vector2, attacker, shield_hit: bool = false) -> void:
	if attacker != null:
		if weapon.has("melee_stage") or (weapon.get("type") == "melee" and not weapon.get("projectile", {}).has("tether")):
			if not actor.UnitEnvironment.melee_contact(actor, attacker): return
		actor.cancel_emergency_return()
	if actor.exploded or (actor.hp > 0 and actor.invulnerable > 0): return
	if actor.repairing_at_depot(): actor.cancel_emergency_return()
	var wreck: bool = actor.hp <= 0
	var unit: Dictionary = actor.model.unit
	var components: Dictionary = weapon.get("damageComponents", {})
	if components.is_empty(): components = {weapon.get("type", "shell"): float(weapon.get("damage", 0))}
	var bonuses: Dictionary = attacker.model.unit.get("attackBonuses", {}) if attacker != null else {}
	var towards: Vector2 = actor.position.direction_to(source)
	var shield_fraction: float = actor.get_parent().projectile_system.shield_ray(actor, source, actor.position) if weapon.get("type", "") == "melee" and attacker != null else INF
	var melee_contact := shield_fraction <= 1.0
	var shielded: bool = not wreck and actor.shield_hp > 0 and (shield_hit or melee_contact) and not weapon.has("trueDamage")
	var critical := 1.25 if not shielded and not weapon.get("areaDamage", false) and attacker != null and Vector2.from_angle(actor.facing).dot(towards) < 0 else 1.0
	var defenses: Dictionary = unit.get("shield", {}).get("defenses", {}) if shielded else unit.get("defenses", {})
	var amount := 0.0
	var beam := 0.0
	for kind in components:
		var group: String = {"meleeBeam": "beam", "meleeShell": "shell"}.get(kind, kind)
		var defense: Dictionary = defenses.get(group, {})
		var attack := float(bonuses.get("melee" if weapon.get("type", "") == "melee" else "shooting", 0))
		if attacker != null: attack += attacker.abilities.attack_bonus("melee" if weapon.get("type", "") == "melee" else "shooting")
		attack += preload("res://scripts/core/unit_balance.gd").material_bonus(bonuses, kind)
		if attacker is WarCombatActor: attack *= attacker.parts.attack_factor
		var value := float(components[kind]) * (1.0 + attack / 100.0)
		var component := maxf(0, value * (1.0 - float(defense.get("percent", 0)) / 100.0) - float(defense.get("flat", 0)))
		amount += component
		if kind == "beam": beam += component
	var beam_share := beam / amount if beam > 0 else 0.0
	amount = float(weapon.get("trueDamage", roundf(amount * critical * (0.75 if actor.guarding else 1.0))))
	if actor.abilities.evasion > 0: amount *= 0.5
	if actor.tackle_remaining > 0 and weapon.get("type", "") == "melee": amount *= 0.5
	if wreck:
		actor.hp -= amount
		if actor.hp <= -actor.attributes.hp * 0.25: actor.explode()
		return
	var hp_before := actor.hp
	if field != null and beam_share > 0 and not shielded and not weapon.has("trueDamage") and weapon.get("type","") != "melee":
		amount -= field.absorb(amount*beam_share,weapon,towards)
	if shielded:
		var spill := maxf(0, amount - actor.shield_hp)
		actor.shield_hp = maxf(0, actor.shield_hp - amount)
		actor.hp -= spill
		if melee_contact:
			var point := source.lerp(actor.position, shield_fraction)
			actor.get_parent().asset_effect("MG_Hit_1", point, source.angle_to_point(actor.position), actor.is_player, false,
				{"shield_block": true, "block_only": true, "elevation": actor.elevation})
		actor.feedback.emit(actor, "shieldHit", {"damage": amount, "spill": spill} if spill > 0 else {"damage": amount})
		if actor.shield_hp == 0:
			actor.visual.shield_visible = false
			actor.arsenal.cancel_broken_weapons()
			actor.feedback.emit(actor, "shieldBreak", {})
	else:
		actor.hp -= amount
		if weapon.get("delivery",{}).get("kind")=="shock":
			actor.knockback -= towards * float(weapon.delivery.get("force",350))
			if actor.get_parent().network!=null and actor.get_parent().is_authority:
				actor.get_parent().network.events.append(["impulse",actor.actor_id,actor.knockback])
		var dp_damage := float(weapon.get("damageProfile", {}).get("direct", {}).get("dp", weapon.get("nativePayload", {}).get("DpDamage", 0)))
		dp_damage *= critical * (0.75 if actor.guarding else 1.0)
		if knocked_down or protection > 0: dp_damage = 0
		var dp_defense: Dictionary = unit.get("defenses", {}).get("dp", {})
		if actor.boosting and actor.abilities.has_passive("assault_armor"): dp_damage *= 0.75
		if actor.arsenal.melee_active() and actor.abilities.has_passive("melee_combo_control"): dp_damage *= 0.75
		actor.dp += maxf(0, dp_damage * (1 - float(dp_defense.get("percent", 0)) * actor.parts.dp_factor / 100) - float(dp_defense.get("flat", 0)) * actor.parts.dp_factor) * (0.5 if actor.tackle_remaining > 0 else 1.0) * (0.5 if actor.abilities.evasion > 0 else 1.0)
		dp_delay = float(unit.get("duel", {}).get("dpRecoveryDelay", 3))
		var duel: Dictionary = unit.get("duel", {})
		var maximum := float(duel.get("dpMax", 1000))
		if actor.dp >= maximum and not knocked_down and protection <= 0:
			actor.tackle_remaining = 0
			actor.stun_remaining = float(duel.get("staggerDuration", 2))
			knocked_down = true
			actor.dp = maximum
			actor.visual.state_clip = "Common_Stagger"
			actor.visual.clock = 0; actor.visual.attack_clip = ""; actor.visual.pose_valid = false
			actor.feedback.emit(actor, "stagger", {})
		elif actor.dp >= maximum * float(duel.get("dazeThresholdRate", 0.75)) and actor.stun_remaining <= 0:
			actor.tackle_remaining = 0
			actor.stun_remaining = float(duel.get("dazeDuration", 1))
			actor.visual.state_clip = "Common_Daze"
			actor.visual.clock = 0; actor.visual.attack_clip = ""; actor.visual.pose_valid = false
			actor.feedback.emit(actor, "daze", {})
		if float(weapon.get("statusStun", 0)) > actor.stun_remaining and protection <= 0 and not knocked_down:
			actor.stun_remaining = float(weapon.statusStun)
			actor.visual.state_clip = "Common_Stun"
			actor.visual.clock = 0; actor.visual.attack_clip = ""; actor.visual.pose_valid = false
			actor.feedback.emit(actor, "stun", {})
		if float(weapon.get("statusBurn", 0)) > 0:
			ignite(float(weapon.statusBurn), attacker, weapon)
		actor.feedback.emit(actor, "hit", {"damage": amount, "source": source, "critical": critical > 1})
	if amount > 0 and actor.get_parent() is WarBattleWorld:
		actor.get_parent().engineering.sfs.hit(actor,hp_before-actor.hp)
	if actor.hp < hp_before: actor.parts.on_hit(actor, weapon, hp_before - actor.hp, hp_before)
	if amount > 0 and actor.get_parent().has_method("record_damage"): actor.get_parent().record_damage(actor, attacker, amount, str(weapon.get("category","")), weapon)
	elif amount == 0 and actor.get_parent().has_method("interrupt_ai_supply"): actor.get_parent().interrupt_ai_supply(actor, attacker)
	actor.flash = 0.12
	if actor.hp <= 0:
		actor.defeat_weapon = weapon_identity(weapon)
		actor.die(attacker)

static func weapon_identity(weapon: Dictionary) -> Dictionary:
	return {"id":str(weapon.get("id","")),"name":str(weapon.get("name","")),"icon":str(weapon.get("icon","")),"category":str(weapon.get("category",""))}
