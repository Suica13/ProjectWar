extends RefCounted
const ACTION_HEAT := 125.0

static func material_bonus(bonuses: Dictionary, component: String) -> float:
	match component:
		"beam", "beamAP", "meleeBeam": return float(bonuses.get("beam", 0))
		"shell", "shellAP", "meleeShell": return float(bonuses.get("shell", 0))
	return 0.0
