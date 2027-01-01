extends SceneTree
# Run with an isolated APPDATA so language selection exercises the real settings panel.
var checks := 0
var failures := 0

func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var session = root.get_node("Session")
	var catalog = root.get_node("Catalog")
	var original := str(session.settings.language)
	var settings = load("res://scenes/shared/settings.tscn").instantiate()
	root.add_child(settings)
	var picker: OptionButton = settings.get_node("Panel/Column/Tabs/Language/Locale")
	# Pass --language ja_JP before -- and --expect-language=ja after it.
	# Reuse the same isolated user directory with a different system locale
	# on the next launch to verify that a saved selection takes precedence.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--expect-language="):
			var expected := arg.trim_prefix("--expect-language=")
			check(original == expected, "Startup language " + original + " expected " + expected)
			check(TranslationServer.get_locale() == expected, "Translation locale on first frame")
			check(picker.selected == session.LANGUAGES.find(expected), "Language picker on first frame")
			var saved = JSON.parse_string(FileAccess.get_file_as_string(session.SETTINGS_PATH))
			check(saved is Dictionary and saved.get("language") == expected, "Startup choice persisted")
			print("STARTUP LANGUAGE ", original, " checks=", checks, " failures=", failures)
	if "--startup-only" in OS.get_cmdline_user_args():
		settings.queue_free()
		quit(1 if failures else 0)
		return
	var source := Label.new()
	source.text = "可用科技点  750"
	root.add_child(source)
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/client_translations.json"))
	var chat = load("res://scripts/ui/room_chat.gd").new()
	var han := RegEx.create_from_string("[一-龥]")
	var slots := RegEx.create_from_string("%(?:02d|d|s|\\.[0-9]f|%)")
	for column in [1, 2, 0]:
		var language: String = ["zh","en","ja"][column]
		picker.select(column)
		picker.item_selected.emit(column)
		await process_frame
		check(session.settings.language == language, "Setting was not applied")
		check(source.text == "可用科技点  750", "Language changes must preserve source text")
		check(source.tr(source.text) == ["可用科技点  750","Research points  750","開発ポイント  750"][column], "Dynamic resource count")
		check(tr("蓄力 73%") == ["蓄力 73%","Charge 73%","チャージ 73%"][column], "Literal percent")
		check(tr("格斗压制 · 1.5s") == ["格斗压制 · 1.5s","Melee clash · 1.5s","格闘制圧・1.5秒"][column], "Decimal timer")
		check(tr("驾驶员 加入了房间").begins_with("驾驶员"), "Player name in server event")
		check(chat._message("吉姆", "整备") == "吉姆: 整备", "Player chat must stay verbatim")
		check(tr("中文自定义ID") != "", "Unknown values must stay visible")
		var gm := tr("吉姆")
		check(catalog.list_units("",gm).any(func(entry):return entry.id == "RGM_79"), "Search by translated name")
		check(catalog.index["RGM_79"].name == "吉姆", "Do not localize game data in place")
		for row in rows:
			var key := str(row[0])
			check(tr(key) == row[column], language + " / " + key)
			if column == 0 or not slots.search(key): continue
			var args := []
			for item in slots.search_all(key):
				match item.get_string():
					"%%": continue
					"%s": args.append("RGM-79")
					_: args.append(7)
			check(tr(key % args) == row[column] % args, language + " / formatted / " + key)
		if column == 1:
			for item in catalog.index.values():
				check(not han.search(tr(item.name)), "Unit name " + item.name)
	picker.item_selected.emit(["zh","en","ja"].find(original))
	chat.free()
	settings.queue_free()
	source.queue_free()
	await process_frame
	print("CLIENT LOCALIZATION checks=%d failures=%d" % [checks,failures])
	quit(1 if failures else 0)
