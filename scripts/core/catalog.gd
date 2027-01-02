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
	var result := _build_model(resource, variant, config)
	if config.has("authored_form"):
		# A snapshot may skip the intermediate unarmored hull entirely.
		if config.authored_form == "ejection":
			for stage in variant.unit.get("abilities",[]):
				if stage.type != "armor_purge": continue
				var hull := purged_model(result,stage,config)
				if hull.unit.get("abilities",[]).any(func(a): return a.type == "ejection"):
					result = hull
				break
		for spec in result.unit.get("abilities",[]):
			if spec.get("id") != config.authored_form or not spec.get("permanent",false): continue
			if spec.type in ["armor_purge","ejection"]:
				result = purged_model(result, spec, config)
			else:
				result = preload("res://scripts/core/unit_form.gd").apply(result,spec.get("form",{}))
			break
	if model_keys.size() < MODEL_CACHE_LIMIT:
		model_keys.append(key)
	else:
		model_cache.erase(model_keys[model_cursor]); model_keys[model_cursor] = key
		model_cursor = (model_cursor + 1) % MODEL_CACHE_LIMIT
	model_cache[key] = result
	return result

# Resolve equipment on the raw kit. The ordinary runtime model has already
# filtered out inactive bindings and hidden the other form's weapon layers.
func system_model(base: Dictionary, form: Dictionary) -> Dictionary:
	const Forms = preload("res://scripts/core/unit_form.gd")
	if form.is_empty(): return base
	if not (form.has("main_slots") or form.has("secondary_slots") or form.has("weapons") or form.has("loadout") or form.has("boostSpeedDelta") or form.has("turnSpeedDelta")):
		return Forms.apply(base, form)
	var resource := definition(base.unit.id)
	var variant := Forms.apply(resource.variant(base.kit), form)
	return _build_model(resource, variant, {})

func _build_model(resource: Resource, variant: Dictionary, config: Dictionary) -> Dictionary:
	var result: Dictionary = Loadouts.build(variant, config)
	preload("res://scripts/core/weapon_balance.gd").apply(result)
	result.weapons=result.weapons.map(func(w):return preload("res://scripts/core/shared_armory.gd").weapon(w))
	preload("res://scripts/core/weapon_visual_rules.gd").apply_animations(result)
	if not result.has("animations"): result.animations = resource.data.animations
	result["audio"] = audio.duplicate(true); result["audio"].merge(resource.data.get("audio", {}), true)
	result["presentation"] = presentation.duplicate(true); result["presentation"].merge(resource.data.get("presentation", {}), true)
	return result

func purged_model(base: Dictionary, spec: Dictionary, config: Dictionary) -> Dictionary:
	var target := str(spec.get("targetUnit",""))
	var next: Dictionary
	if target == "MTank_Top":
		if base.unit.id != "MTank": return base
		next = preload("res://scripts/core/armor_purge.gd").tank_top(base)
	else:
		var chassis: Resource
		if index.has(target):
			chassis = definition(target)
		elif target in ["FF_X7","FF_X_II","FF_X_II_FB","FF_X_II_GP00","MSN_02_Head","RX_78GP03S","FA_78_1_NA"]:
			# Linked hulls can be flown without being listed in the public catalog.
			chassis = load("res://resources/units/" + target + ".tres")
			chassis.ensure_loaded()
		else:
			push_error("Missing separation target: " + target)
			return base
		var kit := str(spec.get("targetKits",{}).get(base.kit,"" if spec.type == "ejection" else base.kit))
		var variant: Dictionary = chassis.variant(kit)
		var target_config := config.duplicate()
		target_config.unit = target
		target_config.kit = variant.id
		target_config.erase("authored_form")
		next = _build_model(chassis, variant, target_config)
	# A change of hull cannot change the purchase price, score or respawn slot.
	for k in ["cost","base_cost","kit_cost"]: next[k] = base[k]
	# Preserve the original kit across a second separation (armor -> hull ->
	# escape craft). This is local model data, never an extra network field.
	next.sortie_identity = base.get("sortie_identity", {
		"unit":{"id":base.unit.id, "name":base.unit.name}, "cost":int(base.cost)})
	next.purge_source = spec
	if spec.type == "ejection": return next
	next.animations = next.animations.duplicate()
	if not next.animations.has("Common_System_A"):
		next.animations.Common_System_A = preload("res://scripts/core/unit_resources.gd").resolve({"$resource":"res://data/library/animations/Common_System_A.json"})
	return next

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
