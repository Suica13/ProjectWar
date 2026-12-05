from pathlib import Path
p=Path('scripts/core/catalog.gd');s=p.read_text(encoding='utf-8').replace('var resource = Definition.new()','var resource = load("res://resources/units/" + id + ".tres")')
s=s.replace('\treturn result\n','''	if config.get("transformed", false) and variant.has("transformed"):
		for key in variant.transformed: result[key] = variant.transformed[key]
	elif config.has("main_slots") or config.has("secondary_slots"):
		var original_slots: Array = variant.main_slots + variant.secondary_slots
		var equipped: Array = result.main_slots + result.secondary_slots
		result.unit = result.unit.duplicate(true)
		for field in ["costIncrement", "boostSpeedPenalty", "turnSpeedPenalty"]:
			var difference := 0.0
			for index in equipped: difference += float(variant.weapons[int(index)].get(field, 0))
			for index in original_slots: difference -= float(variant.weapons[int(index)].get(field, 0))
			if field == "costIncrement": result.cost += difference
			else:
				var target := "equipmentBoostSpeedPenalty" if field == "boostSpeedPenalty" else "equipmentTurnSpeedPenalty"
				result.unit[target] = float(result.unit.get(target, 0)) + difference
	return result
''',1);p.write_text(s,encoding='utf-8')
p=Path('scripts/session.gd');s=p.read_text(encoding='utf-8');s=s.replace('\treset_formation()','''	var terms: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/translations.json"))
	for language in ["zh", "en", "ja"]:
		var translation := Translation.new(); translation.locale = language
		var column: int = ["zh", "en", "ja"].find(language)
		for row in terms:
			if row is Array and row.size() > column: translation.add_message(str(row[0]), str(row[column]))
		TranslationServer.add_translation(translation)
	reset_formation()''',1)
s=s.replace('\nfunc default_config','\n\tTranslationServer.set_locale(str(settings.language))\n\nfunc default_config',1)
p.write_text(s,encoding='utf-8')