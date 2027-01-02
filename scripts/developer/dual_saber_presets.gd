extends RefCounted
## Build normal editable stages, not a second runtime combo system.
const Store = preload("res://scripts/core/authored_catalog.gd")
const BLUE := "EF_BeamSaber_Double_DHDHLDB_Blue"
const SABER := "EF_BeamSaber_Double_"
const CHAINS := {
	"DHDHLDB · Zplus A1 测试机": ["DH", "DHL", "DB"],
	"DHDHL · 左右交替": ["DH", "DHL"],
	"DHDHLDF · 交替接双斩": ["DH", "DHL", "DF"],
	"AAL · 左右斩": ["A", "AL"],
	"AALDF · 左右接双斩": ["A", "AL", "DF"],
	"DA · 双刀齐斩": ["DA"],
	"DBDF · 双刀二连": ["DB", "DF"],
	"BBLDF · 突进接双斩": ["B", "BL", "DF"],
	"BBLDG · 突进接回旋": ["B", "BL", "DG"],
	"DG · 双刀回旋": ["DG"],
	"DE · 双军刀回旋": ["DE"],
}

static func supports(id: String) -> bool:
	return id in [BLUE, SABER+"AALDF", SABER+"BBLDF", SABER+"DBDF", SABER+"DE", "GBO2_"+SABER+"DBDF"]

static func stages(weapon: Dictionary, sequence: Array) -> Array:
	# Read source stages only on explicit application. Preserve the weapon's
	# own blade colour, display index, speed, counter and other properties.
	var alternating := _weapon(SABER+"AALDF")
	var lunging := _weapon(SABER+"BBLDF")
	var test := _weapon(BLUE)
	# DG rotates the chassis 18 x 20 degrees in the MOD. Use the continuous
	# two-edge sweep rather than a stationary guard pose and repeated hits.
	var spin := _weapon("EF_BeamDagger_Double_DG")
	var refs := {
		"DH":test.combos[0], "DHL":test.combos[1], "DB":test.combos[2],
		"A":alternating.combos[0], "AL":alternating.combos[1], "DF":alternating.combos[2],
		"B":lunging.combos[0], "BL":lunging.combos[1], "DG":spin.combos[0], "DE":_weapon(SABER+"DE").combos[0],
	}
	var da: Dictionary = refs.DF.duplicate(true)
	da.clip = "Common_Melee_Double_A"
	da.sourceWindup = 0.45
	da.animationDuration = 1.44
	refs.DA = da
	var result := []
	for code in sequence:
		var stage: Dictionary = refs[code].duplicate(true)
		stage.displayIndex = weapon.displayIndex
		if not stage.has("damageComponents"):
			stage.damageComponents = (spin if code == "DG" else alternating).damageComponents.duplicate()
		var color := "Blue" if weapon.id == BLUE else "Pink"
		for i in stage.swingEffects.size():
			stage.swingEffects[i] = str(stage.swingEffects[i]).replace("_Pink_", "_"+color+"_").replace("_Blue_", "_"+color+"_").trim_suffix("_S")
		result.append(stage)
	return result

static func _weapon(id: String) -> Dictionary:
	return Store.read("res://data/library/weapons/"+id+"/weapon.json")
