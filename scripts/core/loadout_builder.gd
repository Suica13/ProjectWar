extends RefCounted
static func indices(values: Array) -> Array:
	return values.map(func(value): return int(value))
static func build(variant: Dictionary, config: Dictionary) -> Dictionary:
	var result := {"unit": variant.unit, "weapons": variant.weapons, "kit": variant.id, "cost": variant.cost, "main_slots": variant.main_slots, "secondary_slots": variant.secondary_slots, "skills": variant.skills, "exhausts": variant.exhausts}
	if config.get("transformed", false) and variant.has("transformed"):
		result.merge(variant.transformed, true); return result
	if not variant.has("loadout"): return result
	var spec: Dictionary = variant.loadout
	result.unit = variant.unit.duplicate(true)
	result.weapons = variant.weapons.duplicate(true)
	var chosen := {}
	for pair in [["main_slots", "default_main", "main_options"], ["secondary_slots", "default_secondary", "secondary_options"]]:
		var default_key: String = ("ai_" if config.get("ai_preset", false) else "") + str(pair[1])
		var defaults: Array = indices(spec.get(default_key, spec[pair[1]]))
		var requested: Array = config.get(pair[0], defaults)
		var selected: Array = []
		for place in range(defaults.size()):
			var index := int(requested[place]) if place < requested.size() else int(defaults[place])
			if not index in indices(spec[pair[2]][place]) or chosen.has(index): index = int(defaults[place])
			selected.append(index); chosen[index] = true
		result["edit_" + str(pair[0])] = selected
		result[pair[2]] = spec[pair[2]]
	var shield_id := str(config.get("shield_id", spec.default_shield)) if config.get("shield", true) else ""
	if not spec.shields.has(shield_id): shield_id = ""
	var selected_keys := {}
	for key in spec.library:
		if chosen.has(int(spec.library[key].index)) or key in spec.actions: selected_keys[key] = true
	var active := {}
	for key in selected_keys:
		if binding_available(key, false, spec, selected_keys, shield_id, {}): active[key] = true
	var shield: Dictionary = spec.shields.get(shield_id, {})
	if not shield_id.is_empty() and not binding_available(shield_id, true, spec, selected_keys, shield_id, {}): shield = {}; shield_id = ""
	var available := {}
	for key in spec.library:
		var index := int(spec.library[key].index)
		var valid := binding_available(key, false, spec, selected_keys, shield_id, {})
		available[index] = valid or available.get(index, false)
	for index in available:
		if result.weapons[index].get("shieldLocked", false): result.weapons[index].disabled = not available[index]
		result.weapons[index]["binding_unavailable"] = not available[index]
	for key in ["main_slots", "secondary_slots"]:
		result[key] = result["edit_" + key].filter(func(index): return not result.weapons[index].get("placeholder", false) and not result.weapons[index].get("disabled", false) and not result.weapons[index].get("binding_unavailable", false))
	var layers: Array = []
	var native_shield := {}
	for original in spec.layers:
		var layer: Dictionary = original.duplicate(true)
		if layer.get("visibleWhen", {}).get("shieldVisible", false) or layer.name == "Shield_PS":
			if native_shield.is_empty(): native_shield = layer
			continue
		var owners: Array = layer.get("equipmentOwners", [])
		var equipped: Array = owners.filter(func(key): return active.has(key))
		var conditions: Dictionary = layer.get("visibleWhen", {})
		if not owners.is_empty():
			layer.hidden = equipped.is_empty()
			conditions.erase("kit")
			if not equipped.is_empty() and conditions.has("heldWeapon") and not conditions.heldWeapon is Dictionary:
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
			if layer.name in all_layers: layer.hidden = not layer.name in active_layers; layer.visibleWhen.erase("kit")
	if not shield.is_empty():
		var layer: Dictionary = native_shield.duplicate(true) if not native_shield.is_empty() else shield.get("layer", {}).duplicate(true)
		if not layer.is_empty():
			layer.name = str(layer.get("name", "EquippedShield")); layer.texture = "Shield_" + shield_id
			layer.visibleWhen = {"shieldVisible": true}; layer.hidden = false; layer.shieldHitbox = shield.get("hitbox", {"width": 14, "length": 62})
			if not result.unit.skeleton.has(layer.bone): layer.bone = "LeftArm" if result.unit.skeleton.has("LeftArm") else "Body"
			layers.append(layer)
			result.unit.materials.textures[layer.texture] = shield.art
	result.unit.layers = layers
	result.unit.shield = {"id": shield_id, "hp": float(shield.get("hp", 0)), "defenses": shield.get("defenses", {})}
	result["shield_id"] = shield_id; result["shields"] = spec.shields
	var cost := float(shield.get("costIncrement", 0))
	var boost := float(shield.get("boostSpeedPenalty", 0)); var turn := float(shield.get("turnSpeedPenalty", 0))
	var counted := {}
	for key in active:
		var index := int(spec.library[key].index)
		if counted.has(index): continue
		counted[index] = true
		var weapon: Dictionary = result.weapons[index]
		cost += float(weapon.get("costIncrement", 0)); boost += float(weapon.get("boostSpeedPenalty", 0)); turn += float(weapon.get("turnSpeedPenalty", 0))
	result.cost = int(result.unit.stats.cost + cost)
	result.unit.equipmentBoostSpeedPenalty = boost; result.unit.equipmentTurnSpeedPenalty = turn
	return result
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