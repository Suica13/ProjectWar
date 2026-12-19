extends Translation
## Display-only lookup. Controls retain their source text for callbacks and language changes.
## Templates cover HUD counters and other labels formatted before Godot calls tr().
var _terms := {}
var _patterns := {}
var _segments := {}
var _han := RegEx.create_from_string("[一-龥]")
var _slot := RegEx.create_from_string("%(?:02d|d|s|\\.[0-9]f|%)")
var _cache := {}

func configure(language: String, rows: Array) -> void:
	locale = language
	var column := 1 if language == "en" else 2
	for row in rows:
		var key := str(row[0])
		_terms[key] = str(row[column])
	for key: String in _terms:
		if _slot.search(key):
			_add_template(key, _terms[key])
		elif _han.search(key) and key.length() < 64:
			if not _segments.has(key[0]): _segments[key[0]] = []
			_segments[key[0]].append(key)
	for choices: Array in _segments.values():
		choices.sort_custom(func(a, b): return a.length() > b.length())

func _add_template(key: String, value: String) -> void:
	var expr := "^"
	var index := 0
	for match_slot in _slot.search_all(key):
		expr += "\\Q" + key.substr(index, match_slot.get_start() - index) + "\\E"
		match match_slot.get_string():
			"%%": expr += "%"
			"%s": expr += "(.+?)"
			_: expr += "(-?[0-9]+(?:\\.[0-9]+)?)"
		index = match_slot.get_end()
	expr += "\\Q" + key.substr(index) + "\\E$"
	var bucket := key[0] if key[0] != "%" else ""
	if not _patterns.has(bucket): _patterns[bucket] = []
	# User names, room titles and formation names are opaque, even if they match a UI term.
	var literal_args := key in ["%s 加入了房间", "%s 创建了房间", "%s 离开了房间", "%s 加入队伍 %s",
		"房主已离开，房主移交给 %s", "多人房间 / %s", "离线房间 / %s的房间", "%s的房间", "%s · 房主", "删除编组「%s」？"]
	_patterns[bucket].append([RegEx.create_from_string(expr), _format_spec(value), key.split("%")[0], literal_args])

func _format_spec(value: String) -> String:
	# Values are already formatted. Keep leading zeros, decimal precision and literal %.
	return _slot.sub(value.replace("%%", "\u0001"), "%s", true).replace("\u0001", "%%")

func _get_message(src: StringName, context: StringName) -> StringName:
	if context != &"" or src == &"" or src == &"日本語" or src == &"简体中文": return &""
	if _terms.has(src): return _terms[src]
	if _cache.has(src): return _cache[src]
	var text := String(src)
	if text.length() > 2048 or not _han.search(text): return &""
	var result := _render(text, 0)
	if _cache.size() >= 1024: _cache.clear()
	_cache[src] = result
	return result

func _render(text: String, depth: int) -> String:
	if _terms.has(text): return _terms[text]
	var trimmed := text.strip_edges()
	if trimmed.is_empty() or not _han.search(trimmed): return text
	if trimmed != text:
		var offset := text.find(trimmed)
		return text.left(offset) + _render(trimmed, depth) + text.substr(offset + trimmed.length())
	if depth < 4:
		for bucket in [text[0], ""]:
			for spec in _patterns.get(bucket, []):
				if not text.begins_with(spec[2]): continue
				var found: RegExMatch = spec[0].search(text)
				if not found: continue
				var args := []
				for i in range(1, found.get_group_count() + 1):
					var value := found.get_string(i)
					args.append(value if spec[3] else _render(value, depth + 1))
				return spec[1] % args
		for separator in ["\n", "  ", " · ", " / ", "、"]:
			if not text.contains(separator): continue
			var result := PackedStringArray()
			for part in text.split(separator):
				result.append(_render(part, depth + 1))
			return (", " if separator == "、" and locale == "en" else separator).join(result)
	# Composed labels such as weapon variants and concatenated stat names.
	var out := ""
	var i := 0
	while i < text.length():
		var length := 0
		for key: String in _segments.get(text[i], []):
			if text.substr(i, key.length()) == key:
				out += str(_terms[key])
				length = key.length()
				break
		if length == 0:
			out += text[i]
		i += maxi(length, 1)
	return out
