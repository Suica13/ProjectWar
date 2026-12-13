extends RefCounted

const MAX_COLORS := 1024
const MAX_MAP_BYTES := 20000
const MAX_LEGACY_DATA := 50000
static var sources: Dictionary = {}
static var originals: Dictionary = {}
static var color_lists: Dictionary = {}
static var local_textures: Dictionary = {}
static var local_loaded: Dictionary = {}

static func source_for(unit: String, path: String) -> String:
	var catalog = Engine.get_main_loop().root.get_node_or_null("Catalog")
	if catalog == null or unit.is_empty() or not catalog.index.has(unit) or path.length() > 240 or not path.begins_with("res://"):
		return ""
	if not sources.has(unit):
		var allowed := {}
		var definition = catalog.definition(unit)
		for variant in definition.data.get("variants", []):
			var option := {"unit": unit, "kit": str(variant.get("id", ""))}
			var model: Dictionary = catalog.model(option)
			for layer in model.unit.get("layers", []):
				var source := str(model.unit.materials.textures.get(layer.get("texture", ""), ""))
				if not source.is_empty():
					allowed[source] = true
		sources[unit] = allowed
	return path if sources[unit].has(path) else ""

static func original(path: String) -> Image:
	if originals.has(path):
		return originals[path]
	var texture: Texture2D = load(path)
	if texture == null:
		return null
	var image := texture.get_image()
	if image == null or image.is_compressed() and image.decompress() != OK:
		return null
	image.convert(Image.FORMAT_RGBA8)
	originals[path] = image
	return image

static func colors_for(path: String) -> Array:
	if color_lists.has(path):
		return color_lists[path]
	var result: Array = []
	var image := original(path)
	if image == null:
		return result
	var seen := {}
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			var pixel := image.get_pixel(x, y)
			if pixel.a <= 0:
				continue
			var hex := pixel.to_html(false)
			if not seen.has(hex):
				seen[hex] = true
				result.append(hex)
	color_lists[path] = result
	return result

static func valid_hex(value: String) -> bool:
	return value.length() == 6 and value.is_valid_hex_number()

static func validate_mapping(unit: String, path: String, candidate) -> Dictionary:
	if source_for(unit, path).is_empty() or not candidate is Dictionary or candidate.size() > MAX_COLORS:
		return {}
	if JSON.stringify(candidate).length() > MAX_MAP_BYTES:
		return {}
	var available := {}
	for hex in colors_for(path):
		available[hex] = true
	var result := {}
	for key in candidate:
		var old_hex := str(key).trim_prefix("#").to_lower()
		var new_hex := str(candidate[key]).trim_prefix("#").to_lower()
		if valid_hex(old_hex) and valid_hex(new_hex) and available.has(old_hex) and old_hex != new_hex:
			result[old_hex] = new_hex
	return result

static func render(path: String, mapping: Dictionary) -> Image:
	var base := original(path)
	if base == null:
		return null
	var output: Image = base.duplicate()
	if mapping.is_empty():
		return output
	for y in range(base.get_height()):
		for x in range(base.get_width()):
			var pixel := base.get_pixel(x, y)
			if pixel.a <= 0:
				continue
			var hex := pixel.to_html(false)
			if mapping.has(hex):
				var replacement := Color(str(mapping[hex]))
				output.set_pixel(x, y, Color(replacement.r, replacement.g, replacement.b, pixel.a))
	return output

static func legacy_mapping(unit: String, path: String, data: String) -> Dictionary:
	if data.length() > MAX_LEGACY_DATA or source_for(unit, path).is_empty():
		return {}
	var base := original(path)
	if base == null:
		return {}
	var image := Image.new()
	if image.load_png_from_buffer(Marshalls.base64_to_raw(data)) != OK or image.get_size() != base.get_size():
		return {}
	image.convert(Image.FORMAT_RGBA8)
	var candidate := {}
	var conflicts := {}
	for y in range(base.get_height()):
		for x in range(base.get_width()):
			var source_color := base.get_pixel(x, y)
			if source_color.a <= 0:
				continue
			var old_hex := source_color.to_html(false)
			var new_hex := image.get_pixel(x, y).to_html(false)
			if candidate.has(old_hex) and candidate[old_hex] != new_hex:
				conflicts[old_hex] = true
			else:
				candidate[old_hex] = new_hex
	for hex in conflicts:
		candidate.erase(hex)
	return validate_mapping(unit, path, candidate)

static func document_maps(unit: String, document: Dictionary) -> Dictionary:
	if str(document.get("unit", "")) != unit:
		return {}
	var result := {}
	if document.get("parts") is Dictionary:
		for path in document.parts:
			var mapping := validate_mapping(unit, str(path), document.parts[path])
			if not mapping.is_empty():
				result[str(path)] = mapping
	elif document.get("images") is Dictionary:
		for key in document.images:
			var path := str(key).get_slice("|", 1)
			var mapping := legacy_mapping(unit, path, str(document.images[key]))
			if not mapping.is_empty():
				result[path] = mapping
	return result

static func mapping_hash(mapping: Dictionary) -> String:
	var keys: Array = mapping.keys()
	keys.sort()
	var lines := PackedStringArray()
	for key in keys:
		lines.append(str(key) + "=" + str(mapping[key]))
	return "\n".join(lines).sha256_text()

static func clear_local(unit: String) -> void:
	local_textures.erase(unit)
	local_loaded.erase(unit)

static func local_texture(unit: String, path: String) -> Texture2D:
	if not local_loaded.has(unit):
		local_loaded[unit] = true
		local_textures[unit] = {}
		var filename := "user://paint_presets/" + unit.validate_filename() + ".json"
		if FileAccess.file_exists(filename):
			var document = JSON.parse_string(FileAccess.get_file_as_string(filename))
			if document is Dictionary:
				var maps := document_maps(unit, document)
				for source in maps:
					var image := render(str(source), maps[source])
					if image != null:
						local_textures[unit][source] = ImageTexture.create_from_image(image)
	return local_textures.get(unit, {}).get(path)
