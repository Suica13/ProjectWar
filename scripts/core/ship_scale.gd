extends RefCounted
## World units per MS pixel. Authored mount coordinates already include the
## original hull layer scale, so convert them only once.
const WORLD := 2.6
const HULL := 2.0
const MS := 1.0
# Gallop's oversize art was corrected to 0.85 in the source. Preserve it
# by applying the same conversion to every ship rig, including its mounts.
const AUTHORED_HULL := 1.25

static func rig_factor(unit: Dictionary) -> float:
	if unit.get("vehicleController", {}).get("type", "") != "ship": return MS
	return HULL / AUTHORED_HULL
