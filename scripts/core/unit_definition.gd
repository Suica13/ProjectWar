class_name UnitDefinition
extends Resource

@export var unit_id: String
@export_file("*.json") var source_path: String
var data: Dictionary = {}

func ensure_loaded() -> void:
	if data.is_empty():
		data = preload("res://scripts/core/unit_resources.gd").resolve(JSON.parse_string(FileAccess.get_file_as_string(source_path)))
		preload("res://scripts/core/developer_weapon_rules.gd").prepare(data)

func variant(kit: String = "") -> Dictionary:
	ensure_loaded()
	for item in data.variants:
		if item.id == kit:
			return item
	return preload("res://scripts/core/default_kit.gd").select(data)
