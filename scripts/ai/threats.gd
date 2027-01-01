extends RefCounted
const Flights = preload("res://scripts/components/projectile_system.gd")
const NO_MORTAR := {}

static func prepare(ai) -> void:
	var pressure: Dictionary = ai.target_pressure
	pressure.clear()
	for id in ai.memory:
		var target = ai.memory[id].get("target")
		if is_instance_valid(target) and target.hp > 0: pressure[target.actor_id] = int(pressure.get(target.actor_id, 0)) + 1
	# Snapshot membership at 10 Hz. The AI samples the live properties of
	# these slots before every decision batch, even when shots are recycled.
	var slots: Array = ai.threat_slots
	slots.clear()
	for projectile: Flights.Shot in ai.world.projectiles:
		if projectile.life > 0: slots.append(projectile)

static func avoid_projectiles(ai, actor: WarCombatActor, probe_only := false) -> Vector2:
	if ai.threat_cells == 0: return Vector2.ZERO
	return ai.threat_field.avoid(actor.position,actor.velocity,actor.team,probe_only)
