extends SceneTree
# Run against the imported game, never the stripped server project. Validate
# the actual loadout cost and the original (including alternate) paint colors.
func _initialize() -> void:
	call_deferred("bake")

func abort_build(message: String) -> void:
	push_error(message)
	quit(1)

func write_json(path: String, value) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null: return false
	file.store_string(JSON.stringify(value))
	return file.get_error() == OK

func bake() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].is_absolute_path():
		abort_build("Expected the absolute output data directory")
		return
	var folder := args[0]
	var catalog = root.get_node("Catalog")
	var paints = load("res://scripts/network/unit_paints.gd")
	var units := {}
	var colors := {}
	var kits := 0
	for entry in catalog.entries:
		if entry.get("wip", false): continue
		var record := {"tags": entry.tags, "kits": [], "sources": {}}
		for kit in entry.kits:
			var config := {"unit": entry.id, "kit": kit.id}
			var model: Dictionary = catalog.model(config)
			if model.get("kit") != kit.id or not model.has("cost"):
				abort_build("Could not resolve kit %s / %s" % [entry.id, kit.id])
				return
			record.kits.append({"id": kit.id, "cost": int(model.cost)})
			kits += 1
		var art: Dictionary = paints.unit_art(entry.id)
		for source in art:
			if not colors.has(source):
				colors[source] = PackedStringArray(paints.colors_for(source))
			record.sources[source] = true
			for layer in art[source]:
				record.sources[paints.part_key(source, layer)] = true
		units[entry.id] = record
	if units.is_empty() or colors.is_empty() or kits == 0:
		abort_build("Empty unit, paint or kit index")
		return
	var rules = load("res://scripts/core/map_rules.gd")
	var maps: Array = rules.catalog(false)
	if not write_json(folder.path_join("maps/catalog.json"), maps):
		abort_build("Cannot write relay map index")
		return
	# The advance map belongs to its mode only, not the assault map picker.
	maps.append({"id":preload("res://scripts/core/battle_modes.gd").ADVANCE_MAP})
	for map in maps:
		var filename := "maps/%s.json" % map.id
		var data = JSON.parse_string(FileAccess.get_file_as_string("res://data/" + filename))
		if not data is Dictionary:
			abort_build("Missing map " + filename)
			return
		var summary := {}
		for key in ["weather", "timeOfDay", "timeMode", "dayLengthSeconds", "environment"]:
			if data.has(key): summary[key] = data[key]
		if not write_json(folder.path_join(filename), summary):
			abort_build("Cannot write relay map summary " + filename)
			return
	var file := FileAccess.open(folder.path_join("relay_catalog.bin"), FileAccess.WRITE)
	if file == null:
		abort_build("Cannot write relay catalog")
		return
	file.store_var({"version":ProjectSettings.get_setting("application/config/version"), "units":units, "colors":colors})
	if file.get_error() != OK:
		abort_build("Failed to write relay catalog")
		return
	print("RELAY CATALOG units=",units.size()," kits=",kits," images=",colors.size()," maps=",maps.size()," bytes=",file.get_length())
	quit()
