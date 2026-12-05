from pathlib import Path
p=Path('scripts/core/catalog.gd');s=p.read_text(encoding='utf-8').replace('var index: Dictionary = {}','const Loadouts = preload("res://scripts/core/loadout_builder.gd")\nvar model_cache: Dictionary = {}\nvar index: Dictionary = {}')
a=s.index('func model(');b=s.index('func list_units',a)
s=s[:a]+'''func model(config: Dictionary) -> Dictionary:
	var key := JSON.stringify(config)
	if model_cache.has(key): return model_cache[key]
	var resource = definition(str(config.get("unit", "RGM_79")))
	var variant: Dictionary = resource.variant(str(config.get("kit", "")))
	var result: Dictionary = Loadouts.build(variant, config)
	if not result.has("animations"): result.animations = resource.data.animations
	result["runtimeAnimations"] = resource.data.runtimeAnimations
	result["audio"] = resource.data.audio; result["presentation"] = resource.data.presentation
	model_cache[key] = result
	return result

'''+s[b:];p.write_text(s,encoding='utf-8')
p=Path('scripts/session.gd');s=p.read_text(encoding='utf-8').replace('\t\t\tconfig.shield = item.get("shield", true) == true','\t\t\tconfig.shield = item.get("shield", true) == true\n\t\t\tif item.has("shield_id"): config.shield_id = str(item.shield_id)')
s=s.replace('return int(data.cost) - (int(data.unit.get("shield", {}).get("costIncrement", 25)) if not config.get("shield", true) and data.unit.has("shield") else 0)','return int(data.cost)');p.write_text(s,encoding='utf-8')
p=Path('scripts/menu_pages.gd');s=p.read_text(encoding='utf-8').replace('for place in range(mini(5, data.main_slots.size())): _weapon_picker(column, data, int(data.main_slots[place]), place, false)','for place in range(mini(5, data.get("edit_main_slots", data.main_slots).size())): _weapon_picker(column, data, int(data.get("edit_main_slots", data.main_slots)[place]), place, false)').replace('for place in range(data.secondary_slots.size()): _weapon_picker(column, data, int(data.secondary_slots[place]), place, true)','for place in range(data.get("edit_secondary_slots", data.secondary_slots).size()): _weapon_picker(column, data, int(data.get("edit_secondary_slots", data.secondary_slots)[place]), place, true)')
a=s.index('\tvar shield := CheckButton.new()',s.index('func customize'));b=s.index('\tcolumn.add_child(label("单位特性"',a)
s=s[:a]+'''	var shields: Dictionary = data.get("shields", {})
	var shield_ids: Array = [""] + shields.keys()
	var shield_names: Array = ["不装备盾牌"]
	for id in shields: shield_names.append("%s · HP %d · COST %d" % [str(shields[id].get("name", id)), shields[id].hp, shields[id].get("costIncrement", 0)])
	select(column, "盾牌", shield_names, shield_ids.find(data.get("shield_id", "")), func(index):
		Session.formation[custom_slot].shield_id = shield_ids[index]
		Session.formation[custom_slot].shield = not str(shield_ids[index]).is_empty()
		_save(); show_page("customize"))
'''+s[b:]
a=s.index('\tvar ids: Array = []; var names: Array = []',s.index('func _weapon_picker'));b=s.index('\tif ids.is_empty(): return',a)
s=s[:a]+'''	var ids: Array = []; var names: Array = []
	var options: Array = data.get("secondary_options" if secondary else "main_options", [])
	var candidates: Array = options[place] if place < options.size() else range(data.weapons.size())
	var occupied: Array = data.get("edit_main_slots", data.main_slots) + data.get("edit_secondary_slots", data.secondary_slots)
	for raw in candidates:
		var index := int(raw)
		var w: Dictionary = data.weapons[index]
		if w.get("disabled", false) and not w.get("placeholder", false) or w.get("binding_unavailable", false): continue
		if index != current and index in occupied: continue
		ids.append(index); names.append("空槽" if w.get("placeholder", false) else "%s  (+%d COST)" % [w.name, w.get("costIncrement", 0)])
'''+s[b:]
s=s.replace('var selected: Array = data[key].duplicate()','var selected: Array = data.get("edit_" + key, data[key]).duplicate()')
p.write_text(s,encoding='utf-8')