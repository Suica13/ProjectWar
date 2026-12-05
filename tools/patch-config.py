from pathlib import Path
p=Path('scripts/core/catalog.gd');s=p.read_text(encoding='utf-8');s=s.replace('\treturn {"unit": variant.unit', '\tvar result := {"unit": variant.unit');s=s.replace('"skills": variant.skills, "exhausts": variant.exhausts}', '''"skills": variant.skills, "exhausts": variant.exhausts}
	for key in ["main_slots", "secondary_slots"]:
		if config.get(key) is Array:
			var slots: Array = []
			for raw in config[key]:
				var index := int(raw)
				if index >= 0 and index < variant.weapons.size() and not variant.weapons[index].get("disabled", false) and not variant.weapons[index].get("placeholder", false) and not index in slots:
					slots.append(index)
			if not slots.is_empty(): result[key] = slots
	return result''');p.write_text(s,encoding='utf-8')
p=Path('scripts/session.gd');s=p.read_text(encoding='utf-8').replace('\t\t\tformation[index] = config','\t\t\tfor key in ["main_slots", "secondary_slots"]:\n\t\t\t\tif item.get(key) is Array: config[key] = item[key]\n\t\t\tformation[index] = config');s=s.replace('var duel: Dictionary = unit.get("duel", {})','var mobility: Dictionary = unit.get("mobility", {})');a=s.index('\t\t"speed":');b=s.index('\t\t"shield":',a);s=s[:a]+'''\t\t"speed": float(mobility.get("moveSpeed", source.get("walkSpeed", 0.65))) * 240,
		"boost": float(mobility.get("boostSpeed", source.get("boostSpeed", 1.4))) * 240,
'''+s[b:];p.write_text(s,encoding='utf-8')
p=Path('scripts/menu.gd');s=p.read_text(encoding='utf-8').replace('Vector2i(960, 540)','Vector2i(1280, 720)');p.write_text(s,encoding='utf-8')