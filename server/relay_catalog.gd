extends Node
# Built from the client catalog at export. Only playable kits, faction tags and
# valid paint sources/colors belong on the wire. No actor rigs or texture loads.
const PATH := "res://data/relay_catalog.bin"
const Paint := preload("res://scripts/network/paint_mapping.gd")
var index: Dictionary
var colors: Dictionary

func _ready() -> void:
	var file := FileAccess.open(PATH, FileAccess.READ)
	var manifest = file.get_var(false) if file else null
	if not manifest is Dictionary or manifest.get("version") != ProjectSettings.get_setting("application/config/version") or not manifest.get("units") is Dictionary or manifest.units.is_empty() or not manifest.get("colors") is Dictionary:
		push_error("Missing or incompatible relay catalog. Rebuild the server package.")
		get_tree().quit(1)
		return
	index = manifest.units
	colors = manifest.colors

func model(config: Dictionary) -> Dictionary:
	for kit in index[config.unit].kits:
		if kit.id == config.kit: return kit
	# formation() rejects unknown kit IDs before running the COST checks.
	return {}

func validate_paint(unit: String, source: String, mapping) -> Dictionary:
	if source.length() > 270 or not index.has(unit) or not index[unit].sources.has(source):
		return {}
	return Paint.filter_mapping(colors[source.get_slice("::", 0)], mapping)
