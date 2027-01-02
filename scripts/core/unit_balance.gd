extends RefCounted
const ACTION_HEAT := 125.0

# Read the equipped form directly. Its arsenal is built before abilities.reset().
static func melee_speed_multiplier(unit: Dictionary) -> float:
	var multiplier := 1.0
	for ability in unit.get("abilities", []):
		if ability.get("type") == "passive" and ability.has("meleeSpeedMultiplier"):
			multiplier *= clampf(float(ability.meleeSpeedMultiplier), 0.1, 5.0)
	return multiplier

static func material_bonus(bonuses: Dictionary, component: String) -> float:
	match component:
		"beam", "beamAP", "meleeBeam": return float(bonuses.get("beam", 0))
		"shell", "shellAP", "meleeShell": return float(bonuses.get("shell", 0))
	return 0.0

# Apply at creation or when changing capacity. Explicit editor rates remain editable.
static func reset_boost_recovery(unit: Dictionary) -> void:
	var capacity := float(unit.get("boostCapacity", 100))
	if not unit.has("duel"): unit.duel = {}
	unit.duel.boostRecoverSpeed = capacity / 7.5
	unit.duel.boostOverHeatRecoverSpeed = capacity / 5.0
