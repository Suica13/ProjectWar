extends RefCounted
static func indices(values: Array) -> Array:
	return values.map(func(value): return int(value))
static func alternate_variant(variant: Dictionary) -> Dictionary:
	# A second chassis has its own mounts and library. Only kit metadata
	# and fields missing from the alternate definition are inherited.
	var form := variant.duplicate()
	form.erase("transformed")
	form.erase("loadout")
	form.merge(variant.transformed, true)
	return form
static func build(variant: Dictionary, config: Dictionary) -> Dictionary:
	var result := {"unit": variant.unit, "weapons": variant.weapons, "kit": variant.id, "kit_name": variant.get("name", variant.id), "cost": int(variant.unit.stats.cost) + int(variant.cost), "base_cost": int(variant.unit.stats.cost), "kit_cost": int(variant.cost), "main_slots": variant.main_slots, "secondary_slots": variant.secondary_slots, "skills": variant.skills}
	# Flight in space may exchange the armament, but must retain the base
	# hull, drive, shield, ability list and terrain handling.
	var alternate: Dictionary = variant.get("transformed", {})
	result["flight_armament"] = alternate.has("weapons") and (alternate.weapons != variant.weapons or alternate.get("main_slots", variant.main_slots) != variant.main_slots or alternate.get("secondary_slots", variant.secondary_slots) != variant.secondary_slots)
	if config.get("flight_weapons", false) and result.flight_armament:
		var base := config.duplicate()
		base.erase("flight_weapons")
		base.erase("transformed")
		var armed := build(variant, base)
		for key in ["weapons", "main_slots", "secondary_slots"]:
			if alternate.has(key): armed[key] = alternate[key] if key=="weapons" else indices(alternate[key])
		return armed
	if config.get("transformed", false) and variant.has("transformed"):
		var form := alternate_variant(variant)
		var deployed := build(form, {})
		if form.has("animations"): deployed.animations = form.animations
		deployed.flight_armament = result.flight_armament
		return deployed
	if not variant.has("loadout"):
		result.unit = result.unit.duplicate()
		var native: Dictionary = result.unit.get("shield", {})
		if native.has("art") and native.has("texture"):
			result.unit.materials = result.unit.materials.duplicate()
			result.unit.materials.textures = result.unit.materials.textures.duplicate()
			result.unit.materials.textures[native.texture] = native.art
		return finish(result, variant, native)
	var spec: Dictionary = variant.loadout
	result.unit = variant.unit.duplicate(true)
	result.weapons = variant.weapons.duplicate(true)
	var chosen := {}
	# The authored variant is the complete kit. Legacy per-slot and AI overrides
	# cannot change its equipment, cost, or visuals.
	for key in ["main_slots", "secondary_slots"]:
		var selected: Array = indices(variant[key])
		for index in selected: chosen[index] = true
		result["edit_" + key] = selected
	var shield_id := str(spec.default_shield)
	if not spec.shields.has(shield_id): shield_id = ""
	var chosen_ids := {}
	for index in chosen: chosen_ids[str(result.weapons[index].id)] = true
	var selected_keys := {}
	for key in spec.library:
		if chosen_ids.has(str(result.weapons[int(spec.library[key].index)].id)) or key in spec.actions: selected_keys[key] = true
	var active := {}
	for key in selected_keys:
		if binding_available(key, false, spec, selected_keys, shield_id, {}): active[key] = true
	var shield: Dictionary = spec.shields.get(shield_id, {})
	if not shield_id.is_empty() and not binding_available(shield_id, true, spec, selected_keys, shield_id, {}): shield = {}; shield_id = ""
	var available := {}
	var available_without_shield := {}
	for key in spec.library:
		var index := int(spec.library[key].index)
		var valid := binding_available(key, false, spec, selected_keys, shield_id, {})
		available[index] = valid or available.get(index, false)
		if valid and not shield_id.is_empty() and binding_available(key, false, spec, selected_keys, "", {}):
			available_without_shield[index] = true
	for index in available:
		if result.weapons[index].get("shieldLocked", false): result.weapons[index].disabled = not available[index]
		result.weapons[index]["binding_unavailable"] = not available[index]
		if available[index] and not shield_id.is_empty() and not available_without_shield.has(index):
			result.weapons[index]["requiresIntactShield"] = result.weapons[index].id not in shield.get("operableAfterBreak", [])
	for key in ["main_slots", "secondary_slots"]:
		result[key] = result["edit_" + key].filter(func(index): return not result.weapons[index].get("placeholder", false) and not result.weapons[index].get("disabled", false) and not result.weapons[index].get("binding_unavailable", false))
	var layers: Array = []
	var shield_layers: Array[Dictionary] = []
	for original in spec.layers:
		var layer: Dictionary = original.duplicate(true)
		if layer.get("visibleWhen", {}).get("shieldVisible", false) or layer.name == "Shield_PS":
			# A split shield can mount the same art on both arms. Keep both
			# mounts when the editor converts it to one equipment resource.
			if shield_layers.is_empty() or (layer.texture == shield.get("texture","") and layer.texture == shield_layers[0].texture and layer.bone != shield_layers[0].bone):
				shield_layers.append(layer)
			continue
		var owners: Array = [] if layer.get("bodyMounted", false) else layer.get("equipmentOwners", [])
		var equipped: Array = owners.filter(func(key): return active.has(key))
		var conditions: Dictionary = layer.get("visibleWhen", {})
		if not owners.is_empty():
			layer.hidden = equipped.is_empty()
			conditions.erase("kit")
			if not equipped.is_empty() and not conditions.get("heldWeapon") is Dictionary:
				if conditions.has("heldWeapon") or _hand_side(layer) != "":
					conditions.heldWeapon = equipped.map(func(key): return result.weapons[int(spec.library[key].index)].id)
		elif conditions.has("kit"):
			var kit = conditions.kit
			layer.hidden = layer.get("hidden", false) or not (variant.id in kit if kit is Array else variant.id == kit)
			conditions.erase("kit")
		layer.visibleWhen = conditions; layers.append(layer)
	for group in spec.groups:
		var active_layers: Array = []
		var all_layers: Array = []
		for form in group.variants:
			all_layers.append_array(form.layers)
			if form.weapons.any(func(key): return active.has(key)): active_layers = form.layers
		for layer in layers:
			if layer.name in all_layers and (not active_layers.is_empty() or not layer.get("bodyMounted", false)): layer.hidden = not layer.name in active_layers; layer.visibleWhen.erase("kit")
	if not shield.is_empty():
		if shield_layers.is_empty() and not shield.get("layer", {}).is_empty():
			shield_layers.append(shield.layer.duplicate(true))
		for layer in shield_layers:
			layer.name = str(layer.get("name", "EquippedShield")); layer.texture = "Shield_" + shield_id
			layer.visibleWhen = {"shieldVisible": true}; layer.hidden = false; layer.shieldHitbox = shield.get("hitbox", {"width": 14, "length": 62})
			if not result.unit.skeleton.has(layer.bone): layer.bone = "LeftArm" if result.unit.skeleton.has("LeftArm") else "Body"
			if shield.has("damagedArt"):
				layer.damagedTexture = layer.texture + "_Damaged"
				result.unit.materials.textures[layer.damagedTexture] = shield.damagedArt
			layers.append(layer)
			result.unit.materials.textures[layer.texture] = shield.art
	_bind_hand_fallbacks(layers)
	result.unit.layers = layers
	result.unit.shield = {"id": shield_id, "hp": float(shield.get("hp", 0)), "defenses": shield.get("defenses", {})}
	result["shield_id"] = shield_id; result["shields"] = spec.shields
	return finish(result, variant, shield)

# Always overwrite precomputed totals from older imports. Only the selected
# kit and its equipped shield contribute, independent of weapon count.
# A display number describes a pose. Several different guns (and some
# melee weapons) share it. Never infer ownership for stowed or fixed art.
static func _hand_side(layer: Dictionary) -> String:
	var when: Dictionary = layer.get("visibleWhen", {})
	if layer.get("bodyMounted", false) or layer.get("shieldMounted", false) or layer.has("ammoWeapon") \
			or when.has("shieldVisible") or when.get("weaponDisplayIndex") is Dictionary \
			or "NotUsing" in layer.name or preload("res://scripts/core/weapon_visual_rules.gd").mode(layer) != "inherit":
		return ""
	match str(layer.bone):
		"RightWeapon", "ArmR_WeaponRoot", "RightArm": return "right"
		"LeftWeapon", "ArmL_WeaponRoot", "LeftArm": return "left"
	return ""

static func _bind_hand_fallbacks(layers: Array) -> void:
	# Unit-native layers without owners are fallbacks. Prefer an equipped
	# weapon's own art on that same hand, keeping the opposite hand independent.
	var owners := {"left": [], "right": []}
	var fallbacks: Array = []
	for layer in layers:
		if layer.get("hidden", false): continue
		var when: Dictionary = layer.get("visibleWhen", {})
		if not when.has("heldWeapon") and not when.has("weaponDisplayIndex"): continue
		var side := _hand_side(layer)
		if side.is_empty(): continue
		var held = when.get("heldWeapon")
		if held is Array: owners[side].append_array(held)
		elif held is String: owners[side].append(held)
		elif held == null and layer.bone in ["RightWeapon","LeftWeapon","ArmR_WeaponRoot","ArmL_WeaponRoot"]:
			fallbacks.append(layer)
	for layer in fallbacks:
		layer.visibleWhen.heldWeapon = {"not": owners[_hand_side(layer)]}

static func finish(result: Dictionary, variant: Dictionary, shield: Dictionary) -> Dictionary:
	# JSON indices can be floats, but Array.find/has and transport slot
	# validation are type strict. Plain kits skip the library selection path.
	for key in ["main_slots","secondary_slots"]:
		result[key] = indices(result[key])
	result.unit.equipmentBoostSpeedPenalty = float(variant.get("boostSpeedDelta", 0)) + float(shield.get("boostSpeedPenalty", 0))
	result.unit.equipmentTurnSpeedPenalty = float(variant.get("turnSpeedDelta", 0)) + float(shield.get("turnSpeedPenalty", 0))
	return preload("res://scripts/core/unit_weapon_mounts.gd").apply(result)
static func binding_available(key: String, shield: bool, spec: Dictionary, selected: Dictionary, shield_id: String, path: Dictionary) -> bool:
	var ref := ("shield:" if shield else "weapon:") + key
	if path.has(ref): return false
	var entry: Dictionary = spec.shields.get(key, {}) if shield else spec.library.get(key, {})
	var bindings: Array = entry.get("bindings", [])
	if bindings.is_empty(): return true
	var next := path.duplicate(); next[ref] = true
	for binding in bindings:
		var target: String = str(binding).substr(str(binding).find(":") + 1)
		var target_shield: bool = str(binding).begins_with("shield:")
		if (target == shield_id if target_shield else selected.has(target)) and binding_available(target, target_shield, spec, selected, shield_id, next): return true
	return false
