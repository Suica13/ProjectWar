extends RefCounted

# Draw from the six Duel locations once. An absent, invulnerable or already
# broken location consumes the roll just like any other location.
const LOCATIONS := ["head", "backpack", "leftArm", "rightArm", "leftLeg", "rightLeg"]
const BONES := {
	"Head":"head", "Eye":"head", "Head_WeaponRoot":"head",
	"Backpack":"backpack", "Backpack_WeaponRoot":"backpack",
	"LeftArm":"leftArm", "LeftShoulder":"leftArm", "ArmL_WeaponRoot":"leftArm",
	"RightArm":"rightArm", "RightShoulder":"rightArm", "ArmR_WeaponRoot":"rightArm",
	"LeftLeg":"leftLeg", "LeftFoot":"leftLeg", "LegL_WeaponRoot":"leftLeg",
	"RightLeg":"rightLeg", "RightFoot":"rightLeg", "LegR_WeaponRoot":"rightLeg"
}

# Turret and vehicle rigs can mount the same named parts on a shared bone.
const LAYER_PARTS := {
	"Head":"head", "Head_Close":"head", "Eye":"head", "Mortar_Head":"head", "Mortar_Head_Close":"head",
	"ArmL":"leftArm", "ArmL_1":"leftArm", "ShoulderL":"leftArm",
	"ArmR":"rightArm", "ShoulderR":"rightArm",
	"LeftLeg":"leftLeg", "LeftFoot":"leftLeg", "RightLeg":"rightLeg", "RightFoot":"rightLeg"
}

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
	layers.clear()
	supported.clear()
	shield_part = ""
	shield_layer = ""
	if actor.on_foot(): return
	var unit: Dictionary = actor.model.unit
	var mounts := {}
	for slot in actor.model.main_slots + actor.model.secondary_slots:
		var weapon := actor.weapon_data(slot)
		var required: Array = weapon.get("requiredParts", [])
		if "backpack" in required: supported.backpack = true
		if required.size() != 1: continue
		var muzzle: Dictionary = weapon.get("muzzle", {})
		for mount in muzzle.get("mounts", [muzzle]):
			var name := str(mount.get("layer", ""))
			if not name.is_empty() and name not in ["Body", "Crotch", "Head"]: mounts[name] = required[0]
	for layer in actor.visual.render_layers:
		var required: Array = layer.get("requiredParts", [])
		var part := str(required[0]) if not required.is_empty() else str(LAYER_PARTS.get(layer.name, BONES.get(layer.bone, mounts.get(layer.name, ""))))
		if part not in LOCATIONS: continue
		layers[layer.name] = part
		supported[part] = true
		if layer.has("shieldHitbox") or layer.get("visibleWhen", {}).get("shieldVisible", false):
			shield_part = part
			shield_layer = layer.name
	# Some rigs paint the backpack into the torso but still use its thrusters.
	if unit.skeleton.has("Backpack"): supported.backpack = true

func reset(actor: WarCombatActor) -> void:
	death_scattered = false
	ejection_mask = -1
	if not actor.broken_parts.is_empty():
		actor.broken_parts.clear()
		refresh(actor)

func mount_part(mount: Dictionary, alternatives: Array) -> String:
	var part: String = layers.get(mount.get("layer", ""), BONES.get(mount.get("bone", ""), ""))
	if part in alternatives: return part
	# Older paired launchers use the torso or pelvis plus a lateral offset.
	var x := float(mount.get("offset", {}).get("x", 0))
	if x != 0:
		var side := "right" if x > 0 else "left"
		for candidate in alternatives:
			if str(candidate).begins_with(side): return candidate
	return ""

func on_hit(actor: WarCombatActor, weapon: Dictionary, damage: float, hp_before: float) -> void:
	if damage <= 0 or hp_before <= 0 or supported.is_empty() or not actor.get_parent().is_authority: return
	var multiplier := float(weapon.get("partBreakModifier", weapon.get("nativePayload", {}).get("PartBreakModifier", 1.0)))
	if weapon.has("melee_stage") and weapon.melee_stage.has("partBreakMultiplierPercent"):
		multiplier = float(weapon.melee_stage.partBreakMultiplierPercent) * 0.01
	multiplier *= float(weapon.get("hitPartBreakMultiplier", 1.0))
	var unit: Dictionary = actor.model.unit
	var strength := float(unit.get("duel", {}).get("structuralStrength", unit.get("sourceStats", {}).get("partStructuralStrength", 100.0)))
	var threshold := hp_before * maxf(strength, 0.0) / 300.0
	if damage * multiplier * 1.1 <= threshold: return
	if damage * multiplier * randf_range(0.9, 1.1) > threshold:
		break_part(actor, LOCATIONS.pick_random(), true)

func break_part(actor: WarCombatActor, part: String, killing_hit := false) -> bool:
	if not supported.has(part) or actor.broken_parts.has(part) or (actor.hp <= 0 and not killing_hit) or actor.exploded: return false
	if not actor.model.unit.get("duel", {}).get("breakableParts", {}).get(part, true): return false
	scatter(actor, part)
	actor.broken_parts[part] = true
	if part in ["leftArm","rightArm"]: actor.arsenal.interrupt_wrist()
	if part == shield_part and actor.shield_hp > 0:
		actor.shield_hp = 0.0
		actor.visual.shield_visible = false
		actor.feedback.emit(actor, "shieldBreak", {})
	refresh(actor)
	actor.feedback.emit(actor, "partBreak", {"part":part})
	return true

func refresh(actor: WarCombatActor) -> void:
	actor.abilities.cancel_damaged_form()
	var broken := actor.broken_parts
	var arms := int(broken.has("leftArm")) + int(broken.has("rightArm"))
	var legs := int(broken.has("leftLeg")) + int(broken.has("rightLeg"))
	attack_factor = pow(0.9, arms)
	dp_factor = (0.8 if broken.has("backpack") else 1.0) * pow(0.9, legs) * pow(0.95, arms)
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
	var index := LOCATIONS.find(part)
	return (ejection_mask & (1 << (LOCATIONS.size() if index < 0 else index))) != 0

func shield_position(actor: WarCombatActor) -> Vector2:
	var sprite: Sprite2D = actor.visual.sprites.get(shield_layer)
	if sprite != null and actor.presentation_active:
		return sprite.global_position
	return actor.position + actor.visual.position
