extends "res://scripts/network/battle_transport.gd"
var authority: Node
var sequences: Dictionary = {}
const FLAGS := ["drive_axes", "scoped", "fire", "secondary", "guard", "boost", "stick_boost", "system", "boost_system", "flight", "transform", "reload", "reload_secondary", "cycle_secondary", "evade", "tackle", "interact", "drop_device"]
func submit_command(actor_id: int, command: Dictionary) -> bool:
	if not is_instance_valid(authority) or authority.ended or actor_id < 0 or actor_id >= authority.actors.size(): return false
	for key in ["slot","secondary_slot","artillery_slot","aim_zoom"]:
		if command.has(key) and (not (command[key] is int or command[key] is float) or not is_finite(float(command[key]))):return false
	var accepted := {}
	for key in ["move", "aim", "target"]:
		if not command.has(key): continue
		if not command[key] is Vector2 or not command[key].is_finite(): return false
		accepted[key] = command[key]
	for key in FLAGS:
		if command.has(key): accepted[key] = command[key] == true
	if command.has("build_kind"):
		if not preload("res://scripts/maps/field_structures.gd").buildable(command.build_kind) or not command.get("build_point") is Vector2 or not command.build_point.is_finite(): return false
		accepted.build_kind = command.build_kind
		accepted.build_point = command.build_point
	if command.has("pilot"):
		if command.pilot not in ["exit", "board"]: return false
		accepted.pilot = command.pilot
		if command.has("board_target"):
			if not command.board_target is int or command.board_target < 0: return false
			accepted.board_target = command.board_target
	if command.has("return_destination"):
		if not command.return_destination is String or str(command.return_destination).length() > 64: return false
		accepted.return_destination = str(command.return_destination)
	if command.has("artillery_slot"): accepted.artillery_slot = int(command.artillery_slot)
	if command.has("secondary_slot"):
		var slot = command.secondary_slot
		if slot != int(slot) or int(slot) not in authority.actors[actor_id].model.secondary_slots: return false
		accepted.secondary_slot = int(slot)
	if command.has("slot"): accepted.slot = clampi(int(command.slot), 0, authority.actors[actor_id].weapon_ids.size() - 1)
	if command.has("aim_zoom"):
		var value := float(command.aim_zoom)
		if not is_finite(value): return false
		accepted.aim_zoom = clampf(value, 0.1, 3)
	sequences[actor_id] = int(sequences.get(actor_id, 0)) + 1
	command_received.emit(actor_id, int(sequences[actor_id]), accepted)
	return true
# Only the local authority's AI uses this path. Network/player input continues
# through submit_command validation. _accept_command owns the queued copy.
func submit_ai_command(actor_id: int, command: Dictionary) -> bool:
	if not is_instance_valid(authority) or authority.ended or actor_id < 0 or actor_id >= authority.actors.size(): return false
	sequences[actor_id] = int(sequences.get(actor_id, 0)) + 1
	command_received.emit(actor_id, int(sequences[actor_id]), command)
	return true
func request_snapshot() -> void:
	if not is_instance_valid(authority): return
	var actors: Array = []
	for actor in authority.actors:
		actors.append({"id": actor.actor_id, "team": actor.team, "loadout": actor.config.duplicate(true),
			"position": actor.position, "velocity": actor.velocity, "facing": actor.facing,
			"hp": actor.hp, "en": actor.energy, "shield": actor.shield_hp, "dp": actor.dp,
			"boost_heat": actor.boost_heat, "slot": actor.slot, "secondary_slot": actor.secondary_slot,
			"ammo": actor.ammo.duplicate(), "reserves": actor.arsenal.reserves.duplicate(), "weapon_heat": actor.arsenal.heats.duplicate(),
			"system": {"id": actor.abilities.active.get("id",""), "age":actor.abilities.age,"remaining":actor.abilities.remaining,"cooldown":actor.abilities.cooldown,"charge":actor.abilities.charge,"detonation":actor.abilities.detonation_remaining},
			"reload": actor.arsenal.reloads.duplicate(), "respawn": actor.respawn_remaining})
	snapshot_received.emit({"schema": 1, "time": authority.elapsed, "remaining": authority.remaining,
		"gauge": authority.gauge.duplicate(), "score": authority.score.duplicate(), "actors": actors,
		"points": authority.control_points.duplicate(true), "ended": authority.ended})