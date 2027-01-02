extends RefCounted

# Descriptions are indexed by the same 1–3 grades used by the battle kernel.
static var descriptions: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/skill_grades.json"))

static func apply(skill: Dictionary, requested: int) -> void:
	var grade := clampi(requested, 1, 3)
	skill.level = grade
	skill.description = descriptions[skill.id][grade - 1]
	if skill.id == "emergency_evasion":
		skill.boostCost = 125 if grade == 1 else 100
