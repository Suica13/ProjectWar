extends Node
var actor: WarCombatActor
enum Contact { HULL, SHIELD, WRECKED, SHATTERED }
var dp_delay: float:
	get: return actor.state_kernel.dp_delay
	set(value): actor.state_kernel.dp_delay = value
var burn_tick: float:
	get: return actor.state_kernel.burn_tick
	set(value): actor.state_kernel.burn_tick = value
var protection: float:
	get: return actor.state_kernel.protection
	set(value): actor.state_kernel.protection = value
var knocked_down: bool:
	get: return actor.state_kernel.knocked_down
	set(value): actor.state_kernel.knocked_down = value
var burn_weapon: Dictionary = {}
var burn_owner
const Field = preload("res://scripts/components/i_field.gd")
var field: Field

func configure_recovery() -> void:
	var stats: Dictionary = actor.model.unit.get("duel", {})
	actor.state_kernel.configure_recovery(float(stats.get("dpRecoverySpeed", 500)),
		float(stats.get("staggerRecoveryProtectionDuration", 3)))

func reset_field() -> void:
	configure_recovery()
	var unit: Dictionary = actor.model.unit
	var spec: Dictionary = unit.stats.get("iField",{}) if unit.id=="RX_78GP03D" else {}
	if float(spec.get("capacity", 0)) <= 0:
		actor.state_kernel.recovery_field = null
		if field != null:
			field.detach()
			field.queue_free()
			field = null
		return
	if field == null:
		field = Field.new()
		actor.add_child(field)
	field.initialize(actor,spec)
	actor.state_kernel.recovery_field = field

func step(delta: float) -> void:
	actor.state_kernel.step_health(delta)

# Commit gameplay events only on an authoritative pulse. Preserve the source
# of the hit for repair interruption, kill credit, feedback and death.
func _burn_pulse(damage: float) -> void:
	if actor.repairing_at_depot(): actor.cancel_emergency_return()
	if not is_instance_valid(burn_owner): burn_owner = null
	if burn_owner != null and actor.get_parent().has_method("record_damage"):
		actor.get_parent().record_damage(actor, burn_owner, damage, str(burn_weapon.get("category","")), burn_weapon)
	actor.feedback.emit(actor, "burn", {})
	if actor.hp == 0: actor.defeat_weapon = burn_weapon.duplicate(); actor.die(burn_owner)

func ignite(seconds: float, attacker, weapon: Dictionary) -> void:
	if not actor.state_kernel.ignite(seconds): return
	burn_owner = attacker
	burn_weapon = weapon_identity(weapon)

func apply(weapon: Dictionary, source: Vector2, attacker, shield_hit: bool = false) -> void:
	if attacker != null:
		if weapon.has("melee_stage") or (weapon.get("type") == "melee" and not weapon.get("projectile", {}).has("tether")):
			if not actor.UnitEnvironment.melee_contact(actor, attacker): return
		actor.cancel_emergency_return()
	if actor.exploded or (actor.hp > 0 and actor.invulnerable > 0): return
	if actor.repairing_at_depot(): actor.cancel_emergency_return()
	var unit: Dictionary = actor.model.unit
	var components: Dictionary = weapon.get("damageComponents", {})
	if components.is_empty(): components = {weapon.get("type", "shell"): float(weapon.get("damage", 0))}
	var bonuses: Dictionary = attacker.model.unit.get("attackBonuses", {}) if attacker != null else {}
	var towards: Vector2 = actor.position.direction_to(source)
	var shield_fraction: float = actor.get_parent().projectile_system.shield_ray(actor, source, actor.position) if weapon.get("type", "") == "melee" and attacker != null else INF
	var melee_contact := shield_fraction <= 1.0
	var melee: bool = weapon.get("type", "") == "melee"
	var channel := "melee" if melee else "shooting"
	var rear: bool = attacker != null and not weapon.get("areaDamage", false) and Vector2.from_angle(actor.facing).dot(towards) < 0
	var resolved: PackedFloat64Array = actor.state_kernel.resolve_contact(components, bonuses,
		unit.get("defenses", {}), unit.get("shield", {}).get("defenses", {}),
		attacker.abilities.attack_bonus(channel) if attacker != null else 0.0,
		attacker.parts.attack_factor if attacker is WarCombatActor else 1.0, melee, shield_hit or melee_contact,
		rear, float(weapon.get("trueDamage", NAN)), actor.attributes.hp, field, weapon, towards)
	var contact := int(resolved[0])
	if contact >= Contact.WRECKED:
		if contact == Contact.SHATTERED: actor.explode()
		return
	var amount := resolved[1]
	var hp_before := resolved[2]
	var critical := resolved[3]
	if contact == Contact.SHIELD:
		var spill := resolved[4]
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
		if weapon.get("delivery",{}).get("kind")=="shock":
			actor.knockback -= towards * float(weapon.delivery.get("force",350))
			if actor.get_parent().network!=null and actor.get_parent().is_authority:
				actor.get_parent().network.events.append(["impulse",actor.actor_id,actor.knockback])
		var dp_damage := float(weapon.get("damageProfile", {}).get("direct", {}).get("dp", weapon.get("nativePayload", {}).get("DpDamage", 0)))
		var duel: Dictionary = unit.get("duel", {})
		var dp_defense: Dictionary = unit.get("defenses", {}).get("dp", {})
		var maximum := float(duel.get("dpMax", 1000))
		var response: PackedFloat64Array = actor.state_kernel.hit_response(dp_damage, critical,
			actor.abilities.has_passive("assault_armor"),
			actor.arsenal.melee_active() and actor.abilities.has_passive("melee_combo_control"),
			float(dp_defense.get("percent", 0)), float(dp_defense.get("flat", 0)), actor.parts.dp_factor,
			maximum, float(duel.get("dazeThresholdRate", 0.75)), float(duel.get("staggerDuration", 2)),
			float(duel.get("dazeDuration", 1)), float(weapon.get("statusStun", 0)), float(duel.get("dpRecoveryDelay", 3)))
		var event_id := int(response[0])
		var extra_stun := response[1]
		if event_id:
			actor.visual.state_clip = "Common_Stagger" if event_id == 1 else "Common_Daze"
			actor.visual.clock = 0; actor.visual.attack_clip = ""; actor.visual.pose_valid = false
			actor.feedback.emit(actor, "stagger" if event_id == 1 else "daze", {})
		if extra_stun > 0:
			actor.stun_remaining = extra_stun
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
