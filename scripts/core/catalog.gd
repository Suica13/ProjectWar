extends Node

const Definition = preload("res://scripts/core/unit_definition.gd")
const Loadouts = preload("res://scripts/core/loadout_builder.gd")
const MODEL_CACHE_LIMIT := 512
var model_cache: Dictionary = {}
var pilot_model: Dictionary = {}
var model_keys: Array[String] = []
var model_cursor := 0
var index: Dictionary = {}
var entries: Array = []
var definitions: Dictionary = {}
# register() already reads, resolves and validates these documents. Hand the
# resolved document to the first request instead of doing a second disk walk.
var pending_definitions: Dictionary = {}
var production_prices: Dictionary = {}
var effects: Dictionary = {}
var audio: Dictionary = {}
var presentation: Dictionary = {}
var music: Dictionary = {}
var ui: Dictionary = {}

func _ready() -> void:
	var data: Dictionary = preload("res://scripts/core/unit_resources.gd").resolve(JSON.parse_string(FileAccess.get_file_as_string("res://data/catalog.json")))
	production_prices = JSON.parse_string(FileAccess.get_file_as_string("res://data/production_prices.json"))
	entries = data.units.filter(func(item): return OS.has_feature("editor") or not item.get("wip", false))
	effects = data.effects
	audio = data.audio
	presentation = data.get("presentation", {})
	music = data.music
	ui = data.ui
	for entry in entries:
		entry.merge(production_prices.get(entry.id, {}))
		index[entry.id] = entry
	preload("res://scripts/core/authored_catalog.gd").register(self)

func definition(id: String) -> Resource:
	if not index.has(id):
		id = "RGM_79"
	if not definitions.has(id):
		var resource = Definition.new() if index[id].get("authored",false) else load("res://resources/units/" + id + ".tres")
		resource.unit_id = id
		resource.source_path = index[id].file
		if pending_definitions.has(id):
			resource.data = pending_definitions[id]
			pending_definitions.erase(id)
		else:
			resource.ensure_loaded()
			if index[id].get("authored",false): resource.data=preload("res://scripts/core/authored_catalog.gd").resolve(resource.data)
		preload("res://scripts/core/developer_weapon_rules.gd").prepare(resource.data)
		resource.data=preload("res://scripts/core/shared_armory.gd").apply(resource.data)
		definitions[id] = resource
	return definitions[id]

func model(config: Dictionary) -> Dictionary:
	if config.get("unit") == "Pilot":
		if pilot_model.is_empty():
			pilot_model = preload("res://scripts/core/pilot_loadout.gd").build(self)
		return pilot_model
	var key := JSON.stringify(config)
	if model_cache.has(key): return model_cache[key]
	var resource = definition(str(config.get("unit", "RGM_79")))
	var variant: Dictionary = resource.variant(str(config.get("kit", "")))
	var result: Dictionary = Loadouts.build(variant, config)
	preload("res://scripts/core/weapon_balance.gd").apply(result)
	result.weapons=result.weapons.map(func(w):return preload("res://scripts/core/shared_armory.gd").weapon(w))
	preload("res://scripts/core/weapon_visual_rules.gd").apply_animations(result)
	if not result.has("animations"): result.animations = resource.data.animations
	result["audio"] = audio.duplicate(true); result["audio"].merge(resource.data.get("audio", {}), true)
	result["presentation"] = presentation.duplicate(true); result["presentation"].merge(resource.data.get("presentation", {}), true)
	if config.has("authored_form"):
		for spec in variant.unit.get("abilities",[]):
			if spec.get("id")==config.authored_form and spec.get("permanent",false):result=preload("res://scripts/core/unit_form.gd").apply(result,spec.get("form",{}));break
	if model_keys.size() < MODEL_CACHE_LIMIT:
		model_keys.append(key)
	else:
		model_cache.erase(model_keys[model_cursor]); model_keys[model_cursor] = key
		model_cursor = (model_cursor + 1) % MODEL_CACHE_LIMIT
	model_cache[key] = result
	return result

func validate_paint(unit: String, source: String, mapping) -> Dictionary:
	return preload("res://scripts/network/unit_paints.gd").validate_mapping(unit, source, mapping)

func list_units(faction: String = "", query: String = "") -> Array:
	var result: Array = []
	for item in entries:
		if not faction.is_empty() and not preload("res://scripts/core/faction_rules.gd").matches(item.tags, faction): continue
		if not query.is_empty() and not query.to_lower() in (str(item.id) + str(item.name) + tr(str(item.name))).to_lower(): continue
		result.append(item)
	return result

func reload_authored()->void:
	preload("res://scripts/core/unit_resources.gd").cache.clear()
	preload("res://scripts/core/unit_resources.gd").defaults.clear()
	preload("res://scripts/core/unit_resources.gd").visual_defaults.clear()
	preload("res://scripts/core/shared_armory.gd").reload()
	definitions.clear();pending_definitions.clear();model_cache.clear();model_keys.clear();model_cursor=0;index.clear()
	_ready()
