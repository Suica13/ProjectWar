extends RefCounted

# The managed state owns location rules. These two dictionaries are
# projections used to attach visible layers and debris to the same parts.
var _state
var layers := {}
var supported := {}
var shield_part := ""
var attack_factor := 1.0
var dp_factor := 1.0
var boost_pose := false
var ejection_mask := -1
var shield_layer := ""
var death_scattered := false

func bind(actor: WarCombatActor) -> void:
	_state = actor.state_kernel
	var weapons: Array = []
	var pilot := actor.on_foot()
	if not pilot:
		for slot in actor.model.main_slots + actor.model.secondary_slots:
			weapons.append(actor.weapon_data(slot))
	shield_layer = _state.bind_parts(weapons, [] if pilot else actor.visual.render_layers, layers, supported,
		not pilot and actor.model.unit.skeleton.has("Backpack"))
	shield_part = layers.get(shield_layer, "")

func reset(actor: WarCombatActor) -> void:
	death_scattered = false
	ejection_mask = -1
	if not actor.broken_parts.is_empty():
		actor.broken_parts.clear()
		refresh(actor)

func on_hit(actor: WarCombatActor, weapon: Dictionary, damage: float, hp_before: float) -> void:
	if supported.is_empty() or not actor.get_parent().is_authority: return
	var part: String = actor.state_kernel.struck_part(weapon, actor.model.unit, damage, hp_before)
	if not part.is_empty(): break_part(actor, part, true)

func break_part(actor: WarCombatActor, part: String, killing_hit := false) -> bool:
	if not actor.state_kernel.can_break_part(actor.model.unit, part, supported.has(part), killing_hit): return false
	scatter(actor, part)
	if actor.state_kernel.detach_part(part, shield_part):
		actor.visual.shield_visible = false
		actor.feedback.emit(actor, "shieldBreak", {})
	refresh(actor)
	actor.feedback.emit(actor, "partBreak", {"part":part})
	return true

func refresh(actor: WarCombatActor) -> void:
	actor.abilities.cancel_damaged_form()
	attack_factor = actor.state_kernel.part_attack
	dp_factor = actor.state_kernel.part_dp
	actor.motor.configure(actor.model)
	actor.arsenal.cancel_broken_weapons()
	actor.visual.last_flags = -1
	actor.visual.pose_valid = false

func scatter(actor: WarCombatActor, part: String = "") -> void:
	if death_scattered or actor.on_foot(): return
	if part.is_empty(): death_scattered = true
	var world = actor.get_parent()
	if not actor.presentation_active or not actor.visible or not is_instance_valid(world) or not "part_debris" in world or world.headless_worker: return
	# One independent bit per location, shared by all layers of that location.
	# Network peers derive the same mask even when some snapshots are culled.
	if ejection_mask < 0:
		if world.network != null:
			var roll := RandomNumberGenerator.new()
			roll.seed = hash([int(LobbyClient.battle.get("seed", 0)), actor.actor_id, world.network.owners.epoch(actor)])
			ejection_mask = roll.randi()
		else:
			ejection_mask = world.part_debris.rng.randi()
	if part.is_empty() or ejects(part):
		world.part_debris.capture(actor, part)

func ejects(part: String) -> bool:
	return _state.part_ejects(ejection_mask, part)

func shield_position(actor: WarCombatActor) -> Vector2:
	var sprite: Sprite2D = actor.visual.sprites.get(shield_layer)
	if sprite != null and actor.presentation_active:
		return sprite.global_position
	return actor.position + actor.visual.position
