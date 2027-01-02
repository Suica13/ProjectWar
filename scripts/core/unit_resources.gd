extends RefCounted
# Serialized resources stay separate; callers receive private mutable copies.
# Sub-nanopixel rotation residue is treated as zero. Real offsets are retained.
const COORDINATE_ZERO_TOLERANCE := 0.000000001
const ROOT := "res://data/library/"
const MERGED_WEAPONS := {"ZN_TwinBeamSword_AF_A":"ZN_TwinBeamSword_AF", "ZN_HeatSword_BF_B":"ZN_HeatSword_BF"}
const METADATA = ["nativeTiming", "sourceSkeleton", "balanceSource", "sourceName", "levelSource", "legacyBalance", "nativeLayoutRevision", "nativeCombatRevision", "accuracyDefaultsVersion", "mobilityModifierVersion", "resistanceImportVersion", "durabilityImportVersion", "energyImportVersion", "artilleryCostImportVersion"]
const DUEL_FIELDS = ["groundHeight", "dpMax", "dpRecoverySpeed", "dpRecoveryDelay", "staggerDuration", "dazeThresholdRate", "dazeDuration", "staggerRecoveryProtectionDuration", "boostFuelStartUse", "boostFuelUsePerSecond", "boostRecoverSpeed", "boostOverHeatRecoverSpeed"]
const UNIT_LEGACY = ["weapons", "weaponKits", "animations", "refits", "production", "defaultWeaponKit", "aiWeaponKits"]
const EXTRA_METADATA = ["source", "sourceRig", "pilotRequirementSource", "unlock", "unlocks", "unlockUnits", "nativeMissileCycle", "nativeProjectile", "nativeProjectilePresentation", "balanceReference", "balanceTemplate", "balanceStatus", "sourceWeapons", "attack", "runtimeAnimations", "sourceTrigger"]
static var defaults: Dictionary = {}
static var visual_defaults: Dictionary = {}
static var cache: Dictionary = {}
static var save_error: Error = OK

static func resolve(value, stack: Array = []):
	if value is Array: return value.map(func(item): return resolve(item, stack))
	if not value is Dictionary: return value
	if value.has("$visual"):
		var spec: Dictionary = resolve({"$resource": value["$visual"]}, stack)
		if not spec.has("layer"): return {}
		var layer := apply_patch(spec.layer, value.get("overrides", {}), true)
		layer["$texturePath"] = spec.texturePath
		return layer
	if value.has("$resource"):
		var ref: String = str(value["$resource"])
		if ref.ends_with("/weapon.json") and ref.begins_with(ROOT + "weapons/"):
			var weapon_id := ref.get_base_dir().get_file()
			if MERGED_WEAPONS.has(weapon_id): ref = ROOT + "weapons/" + MERGED_WEAPONS[weapon_id] + "/weapon.json"
		if not ref.begins_with(ROOT) or ".." in ref or ref in stack:
			push_error("Invalid or cyclic unit resource: " + ref); return {}
		if not cache.has(ref):
			if not FileAccess.file_exists(ref): push_error("Missing unit resource: " + ref); return {}
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(ref))
			cache[ref] = resolve(parsed, stack + [ref])
		var stored = cache[ref]
		if value.get("overrides") is Dictionary and stored is Dictionary: return apply_patch(stored, resolve(value.overrides, stack), true)
		return stored.duplicate(true) if stored is Dictionary or stored is Array else stored
	# Inheritance patches describe serialized fields, including $resource changes.
	# Apply them before resolving references so deletion markers cannot be mistaken
	# for resource paths and switching rig types replaces the intended bones.
	if value.get("variants") is Array and not value.variants.is_empty():
		value = expand_variants(value)
	var result: Dictionary = {}
	for key in value: result[key] = resolve(value[key], stack)
	if result.get("variants") is Array and not result.variants.is_empty() and result.variants[0].get("unit") is Dictionary:
		bind_visuals(result)
		for variant in result.variants:
			convert_loadout(variant, false)
			if variant.has("transformed"): convert_loadout(variant.transformed, false)
			for ability in variant.unit.get("abilities", []):
				if ability.get("form") is Dictionary: convert_loadout(ability.form, false)
	return result

static func pack(value):
	if value is Array: return value.map(pack)
	if not value is Dictionary or value.has("$resource"): return value
	value=value.duplicate(true)
	if value.get("stats") is Dictionary and value.has("skeleton"): value.stats.erase("en")
	clean_weapon(value)
	if value.get("variants") is Array and not value.variants.is_empty() and value.variants[0].get("unit") is Dictionary:
		value=value.duplicate(true)
		clean_propulsion(value)
		prepare_visuals(value)
	if value.get("loadout") is Dictionary and value.get("weapons") is Array:
		value = value.duplicate(true)
		convert_loadout(value, true)
	var result: Dictionary = {}
	for key in value:
		if key in METADATA or key in EXTRA_METADATA: continue
		if value.has("skeleton") and value.has("materials") and key in UNIT_LEGACY: continue
		var item = value[key]
		if key in ["animations", "runtimeAnimations", "audio", "presentation", "effects"] and item is Dictionary:
			result[key] = {}
			for label in item:
				var entry = item[label]
				result[key][label] = write_resource("animations" if key in ["animations", "runtimeAnimations"] else key, str(label), entry) if entry is Dictionary or entry is Array else entry
		elif key == "shield" and item is Dictionary and item.has("id") and (item.has("art") or item.get("integrated",false)):
			result[key] = write_resource("shields", str(item.id), item)
		elif key == "shields" and item is Dictionary and value.has("default_shield"):
			result[key] = {}
			for id in item:
				result[key][id] = write_resource("shields", str(id), item[id])
		elif key in ["weapons", "skills", "abilities"] and item is Array:
			result[key] = []
			for entry in item:
				result[key].append(write_resource(key, str(entry.get("id", key)), entry) if entry is Dictionary else entry)
		elif key == "godotMotion" and item is Dictionary:
			result[key] = write_resource("motions", "motion", item)
		else: result[key] = pack(item)
	if result.get("duel") is Dictionary:
		for key in result.duel.keys():
			if not key in DUEL_FIELDS: result.duel.erase(key)
	if result.get("library") is Dictionary and result.has("layers"):
		for entry in result.library.values(): entry.erase("layers")
	if result.get("variants") is Array and not result.variants.is_empty() and result.variants[0].get("unit") is Dictionary:
		result.originalMod = value.get("originalMod", {"unit": value.get("id", ""), "file": value.variants[0].unit.get("source", "")})
		if defaults.is_empty(): defaults = resolve(JSON.parse_string(FileAccess.get_file_as_string("res://data/catalog.json")))
		for field in ["audio", "presentation"]:
			if not result.has(field): continue
			for key in result[field].keys():
				if resolve(result[field][key]) == defaults.get(field, {}).get(key): result[field].erase(key)
			if result[field].is_empty(): result.erase(field)
		var base: Dictionary = result.variants[0]
		for index in range(1, result.variants.size()):
			var variant: Dictionary = result.variants[index]
			if variant.has("$variant"): continue
			result.variants[index] = {"$variant": 0, "id": variant.id, "overrides": difference(base, variant)}
	return result

static func write_resource(category: String, label: String, value) -> Dictionary:
	if value is Dictionary and value.has("$resource"): return value
	var safe := ""
	for character in label:
		safe += character if character.to_lower() in "abcdefghijklmnopqrstuvwxyz0123456789_-" else "_"
	safe = safe.left(64)
	if safe.is_empty(): safe = "resource"
	var packed = pack(value)
	var serialized := format_json(packed)
	var stem := ROOT + category + "/" + safe + ("/weapon" if category == "weapons" else "")
	var ref := stem + ".json"
	var number := 2
	while FileAccess.file_exists(ref):
		var existing = JSON.parse_string(FileAccess.get_file_as_string(ref))
		if existing == packed: return {"$resource": ref}
		# Keep per-kit targets and passive levels on the loadout, not in duplicate files.
		var linked_ability := category == "abilities" and (label in ["armor_purge","ejection","EXAM","HADES"] or preload("res://scripts/core/skill_grades.gd").descriptions.has(label))
		if (category in ["weapons", "shields"] or linked_ability) and existing is Dictionary and existing.get("id") == packed.get("id"):
			var overrides := difference(existing, packed)
			# A kit owns its mounts and equipment dependencies. Combat stats
			# and artwork are edited once in the shared shield resource.
			if category == "shields":
				for field in overrides.keys():
					if field not in ["layer","bindings","bindingMode","operableAfterBreak","requiredParts","blockChance","coverage","damagedArt"]: overrides.erase(field)
			return {"$resource": ref} if overrides.is_empty() else {"$resource": ref, "overrides": overrides}
		ref = stem + "_" + str(number) + ".json"
		number += 1
	if not FileAccess.file_exists(ref):
		var error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(ref.get_base_dir()))
		if error != OK: save_error = error; return {}
		var file := FileAccess.open(ref, FileAccess.WRITE)
		if file == null: save_error = FileAccess.get_open_error(); return {}
		file.store_string(serialized + "\n")
		if file.get_error() != OK: save_error = file.get_error()
	return {"$resource": ref}

static func difference(base: Dictionary, value: Dictionary) -> Dictionary:
	var patch: Dictionary = {}
	for key in base:
		if not value.has(key): patch[key] = {"$delete": true}
	for key in value:
		if base.has(key) and values_equal(base[key], value[key]): continue
		patch[key] = difference(base[key], value[key]) if base.get(key) is Dictionary and value[key] is Dictionary else value[key]
	return patch

static func apply_patch(base: Dictionary, patch: Dictionary, final_resource := false) -> Dictionary:
	var result := base.duplicate(true)
	for key in patch:
		if patch[key] is Dictionary and patch[key].get("$delete", false): result.erase(key)
		elif patch[key] is Dictionary and (final_resource or result.get(key) is Dictionary):
			# A shared weapon can lose its old muzzle between saves. Consume
			# obsolete deletion markers only after variant inheritance.
			result[key] = apply_patch(result[key] if result.get(key) is Dictionary else {}, patch[key], final_resource)
		else: result[key] = patch[key]
	return result

static func bind_layers(unit: Dictionary, layers: Array):
	for layer in layers:
		if layer.has("$texturePath"):
			unit.materials.textures[layer.texture] = layer["$texturePath"]
			layer.erase("$texturePath")

static func bind_visuals(value):
	if value is Array:
		for item in value: bind_visuals(item)
	elif value is Dictionary:
		if value.get("unit") is Dictionary and value.unit.get("materials") is Dictionary:
			bind_layers(value.unit, value.unit.get("layers", []))
			bind_layers(value.unit, value.get("loadout", {}).get("layers", []))
		for item in value.values(): bind_visuals(item)

static func prepare_visuals(value):
	if value is Array:
		for item in value: prepare_visuals(item)
	elif value is Dictionary:
		if value.get("unit") is Dictionary and value.unit.get("materials", {}).get("textures") is Dictionary:
			if visual_defaults.is_empty() and FileAccess.file_exists("res://data/weapon_visuals.json"):
				visual_defaults = JSON.parse_string(FileAccess.get_file_as_string("res://data/weapon_visuals.json"))
			var unit: Dictionary = value.unit
			var moved: Dictionary = {}
			for collection in [unit.get("layers", []), value.get("loadout", {}).get("layers", [])]:
				for index in range(collection.size()):
					var layer: Dictionary = collection[index]
					var label: String = str(layer.get("name", ""))
					if layer.get("bodyMounted", false) or label in ["ArmR","ArmL"]: continue
					# A negative visibility rule on a stowed body part has no weapon owner.
					var held = layer.get("visibleWhen", {}).get("heldWeapon")
					var weapon_layer: bool = label.begins_with("Armory_") or "_NotUsing" in label or not layer.get("equipmentOwners", []).is_empty() or held is String or held is Array or layer.has("weaponVisual")
					for weapon in value.get("weapons", []):
						if label == weapon.get("id", "") or label == str(weapon.get("muzzle", {}).get("layer", "")): weapon_layer = true
					if not weapon_layer or not unit.materials.textures.has(layer.get("texture", "")): continue
					var texture_path: String = unit.materials.textures[layer.texture]
					var key: String = layer.name + "|" + texture_path
					var reference: Dictionary = visual_defaults.get(key, {})
					if reference.is_empty():
						var owner := str(layer.get("visibleWhen", {}).get("heldWeapon", ""))
						if owner.is_empty():
							for weapon in value.get("weapons", []):
								var id := str(weapon.get("id", ""))
								if id != "none" and label.contains(id) and id.length() > owner.length(): owner = id
						if owner.is_empty(): owner = "_attachments"
						owner = owner.validate_filename()
						reference = write_resource("weapons/" + owner + "/visuals", layer.name, {"layer": layer, "texturePath": texture_path})
					if reference.is_empty(): continue
					var baseline: Dictionary = resolve(reference)
					var overrides := difference(baseline.layer, layer)
					collection[index] = {"$visual": reference["$resource"]}
					if not overrides.is_empty(): collection[index].overrides = overrides
					moved[layer.texture] = true
			for key in moved: unit.materials.textures.erase(key)
		for item in value.values(): prepare_visuals(item)

# Named references are expanded only after variant inheritance is applied.
static func weapon_names(weapons: Array) -> Array:
	var ids: Array = []
	for weapon in weapons: ids.append(str(resolve(weapon).get("id", "")))
	var names: Array = []
	var seen: Dictionary = {}
	for id in ids:
		seen[id] = seen.get(id, 0) + 1
		names.append(id + "#" + str(seen[id]) if ids.count(id) > 1 else id)
	var unique: Dictionary = {}
	for name in names: unique[name] = true
	if names.size() != unique.size():
		push_error("Ambiguous weapon names")
		save_error = ERR_INVALID_DATA
	return names

static func convert_slot(value, names: Array, to_names: bool):
	if value is Array: return value.map(func(item): return convert_slot(item, names, to_names))
	if to_names:
		if value is String: return value
		if (value is int or value is float) and value == int(value) and int(value) >= 0 and int(value) < names.size(): return names[int(value)]
		push_error("Invalid weapon slot: " + str(value))
	else:
		if value is int or value is float: return value
		var index := names.find(MERGED_WEAPONS.get(value, value))
		if index >= 0: return index
		push_error("Unknown weapon: " + str(value))
	save_error = ERR_INVALID_DATA
	return value

static func convert_loadout(variant: Dictionary, to_names: bool):
	if not variant.get("loadout") is Dictionary or not variant.get("weapons") is Array: return
	var names := weapon_names(variant.weapons)
	var loadout: Dictionary = variant.loadout
	for key in ["default_main", "default_secondary", "main_options", "secondary_options"]:
		loadout.erase(key)
	for entry in loadout.get("library", {}).values():
		if to_names and entry.has("index"):
			entry.weapon = convert_slot(entry.index, names, true)
			entry.erase("index")
		elif not to_names and entry.has("weapon"):
			entry.index = convert_slot(entry.weapon, names, false)
			entry.erase("weapon")

static func format_json(value, depth: int = 0) -> String:
	var pad := "  ".repeat(depth)
	var indent := pad + "  "
	var parts: PackedStringArray = []
	if value is Array:
		if value.all(func(item): return not item is Array and not item is Dictionary):
			for item in value: parts.append(JSON.stringify(item, "", false, true))
			return "[" + ", ".join(parts) + "]"
		for item in value: parts.append(indent + format_json(item, depth + 1))
		return "[\n" + ",\n".join(parts) + "\n" + pad + "]"
	if value is Dictionary:
		if value.is_empty(): return "{}"
		for key in value: parts.append(indent + JSON.stringify(str(key)) + ": " + format_json(value[key], depth + 1))
		return "{\n" + ",\n".join(parts) + "\n" + pad + "}"
	return JSON.stringify(value, "", false, true)

static func clean_propulsion(document: Dictionary):
	var removed: Dictionary = {}
	var used: Dictionary = {}
	strip_propulsion_layers(document, removed, used)
	strip_propulsion_textures(document, removed, used)

static func strip_propulsion_layers(value, removed: Dictionary, used: Dictionary):
	if value is Array:
		for item in value: strip_propulsion_layers(item, removed, used)
	elif value is Dictionary:
		if value.get("layers") is Array:
			var kept: Array = []
			for layer in value.layers:
				# Loadout group variants store layer IDs, not sprite definitions.
				if not layer is Dictionary:
					kept.append(layer)
					continue
				if str(layer.get("name", "")).contains("Boost"):
					if layer.has("texture"): removed[layer.texture] = true
				else:
					kept.append(layer)
					if layer.has("texture"): used[layer.texture] = true
			value.layers = kept
		if value.get("unit") is Dictionary and value.get("weapons") is Array: value.erase("exhausts")
		for item in value.values(): strip_propulsion_layers(item, removed, used)

static func strip_propulsion_textures(value, removed: Dictionary, used: Dictionary):
	if value is Array:
		for item in value: strip_propulsion_textures(item, removed, used)
	elif value is Dictionary:
		if value.get("textures") is Dictionary:
			for key in removed:
				if not used.has(key): value.textures.erase(key)
		for item in value.values(): strip_propulsion_textures(item, removed, used)

static func clean_weapon(w: Dictionary):
	if not w.has("id") or not (w.has("tuning") or w.has("nativePayload")): return
	w.erase("boostSpeedPenalty")
	w.erase("turnSpeedPenalty")
	for key in ["min","max","en","hitsPerShot","changeHeldWeapon","presentationFamily","editorOverrides"]: w.erase(key)
	if w.get("parameters") is Dictionary:
		var keep: Array = ["kind"]
		if w.get("type", "") == "beam": keep.append_array(["heat","recovery","overheatedRecovery"])
		if float(w.get("chargeSeconds",0)) > 0: keep.append_array(["damage2","speed2","heat2"])
		for key in w.parameters.keys():
			if not key in keep: w.parameters.erase(key)
		if w.parameters.is_empty(): w.erase("parameters")
	var native: Dictionary = w.get("nativePayload", {})
	if native.has("ProjectileExplosionRange") or native.has("ProjectileBlastRange"):
		var radii = preload("res://scripts/core/weapon_distances.gd")
		if not w.has("explosionRadius"): w.explosionRadius = radii.outer(w)
		if not w.has("explosionInnerRadius"): w.explosionInnerRadius = 0 if w.has("explosionEdgeMultiplier") else radii.inner(w)
		native.erase("ProjectileExplosionRange"); native.erase("ProjectileBlastRange")
	for mount in w.get("muzzle",{}).get("mounts",[w.get("muzzle",{})]):
		for key in ["x","y"]:
			if mount.get("point") is Dictionary and absf(float(mount.point.get(key,0))) < COORDINATE_ZERO_TOLERANCE: mount.point[key] = 0

static func expand_variants(value: Dictionary) -> Dictionary:
	var expanded = value.duplicate(true)
	var base: Dictionary = expanded.variants[0]
	for index in range(1, expanded.variants.size()):
		if expanded.variants[index].get("$variant", -1) == 0:
			expanded.variants[index] = apply_patch(base, expanded.variants[index].get("overrides", {}))
		if expanded.variants[index].get("unit", {}).get("$unit", -1) == 0:
			expanded.variants[index].unit = apply_patch(base.unit, expanded.variants[index].unit.get("overrides", {}))
	return expanded

static func values_equal(a, b) -> bool:
	# Equipment conditions may switch between a single ID and a list of IDs.
	# GDScript cannot directly compare Array/String operands.
	if typeof(a) == typeof(b): return a == b
	if (a is int or a is float) and (b is int or b is float): return a == b
	return false
