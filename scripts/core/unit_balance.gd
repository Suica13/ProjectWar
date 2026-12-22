extends RefCounted
# Imported defense percentages already include the source conversion (/2).
# Apply once to the resolved loadout, never to authored or shared variant data.
const ACTION_HEAT := 125.0
const BONUS := 10.0

static func apply(model: Dictionary) -> void:
	var unit: Dictionary = model.unit.duplicate()
	var bonuses: Dictionary = unit.get("attackBonuses", {}).duplicate()
	for kind in ["beam", "shell"]:
		bonuses[kind] = float(bonuses.get(kind, 0)) + BONUS
	unit.attackBonuses = bonuses
	var defenses: Dictionary = unit.get("defenses", {}).duplicate(true)
	for kind in ["beam", "shell", "melee", "dp", "sp"]:
		var defense: Dictionary = defenses.get(kind, {"flat":0.0})
		defense.percent = float(defense.get("percent", 0)) + BONUS
		defenses[kind] = defense
	unit.defenses = defenses
	model.unit = unit

static func material_bonus(bonuses: Dictionary, component: String) -> float:
	match component:
		"beam", "beamAP", "meleeBeam": return float(bonuses.get("beam", 0))
		"shell", "shellAP", "meleeShell": return float(bonuses.get("shell", 0))
	return 0.0
