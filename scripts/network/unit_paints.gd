extends RefCounted

const MAX_COLORS := 1024
const MAX_MAP_BYTES := 20000
const MAX_LEGACY_DATA := 50000
static var pixels := {}

static func part_key(path: String, layer: String) -> String:
	return path + "::" + layer.sha256_text().left(16)

static func base_path(key: String) -> String:
	return key.get_slice("::", 0)

static var sources: Dictionary = {}
static var originals: Dictionary = {}
static var color_lists: Dictionary = {}
static var local_textures: Dictionary = {}
static var local_loaded: Dictionary = {}

# Both the editor and save/network validation must see the same alternate art.
static func unit_art(unit: String) -> Dictionary:
	var catalog = Engine.get_main_loop().root.get_node_or_null("Catalog")
	if catalog == null or not catalog.index.has(unit): return {}
	var result := {}
	var extras := {}
	for variant in catalog.definition(unit).data.variants:
		var forms := [catalog.model({"unit": unit, "kit": variant.id})]
		if variant.has("transformed"):
			forms.append(catalog.model({"unit":unit,"kit":variant.id,"transformed":true}))
		for form_index in forms.size():
			var model: Dictionary = forms[form_index]
			var materials: Dictionary = model.unit.materials
			var textures: Dictionary = materials.textures
			var layers: Array = model.unit.layers.duplicate()
			if form_index==0:
				layers.append_array(variant.unit.layers)
				layers.append_array(variant.get("loadout",{}).get("layers",[]))
			for layer in layers:
				var id := str(layer.get("name",""))
				var bone := str(layer.get("bone",""))
				var path: String = textures.get(layer.get("texture",""),"")
				_art(result,path,id,bone,"变形" if form_index!=0 else "")
				if layer.has("paintScope") and result.has(path) and result[path].has(id):
					result[path][id].scope = layer.paintScope
				for pose in ["held","holstered"]:
					var alt: Dictionary = layer.get("weaponVisual",{}).get(pose,{})
					if alt.has("texture"):
						_art(result,textures.get(alt.texture,""),id,alt.get("bone",bone),"手持" if pose=="held" else "收纳")
			for item in model.weapons:
				var swaps: Dictionary = item.get("attackTextures",{})
				for id in swaps: _art(result,textures.get(swaps[id],""),id,"","动作")
			for shield in model.get("shields",{}).values():
				var layer: Dictionary = shield.get("layer",{})
				for field in ["art","loadedArt"]:
					var file := str(shield.get(field,""))
					if file.is_empty(): continue
					if not file.begins_with("res://"): file = "res://assets/"+file
					_art(result,file,layer.get("name","Shield"),layer.get("bone",""),"装填" if field=="loadedArt" else "")
			for token in textures:
				var path := str(textures[token])
				if path!=materials.get("icon",""): extras[path] = str(token).get_basename()
	for path in extras:
		if not result.has(path): _art(result,path,extras[path],"","差分")
	return result

static func _art(result: Dictionary,path: String,id: String,bone: String,variant: String):
	if path.is_empty() or id.is_empty() or not path.begins_with("res://assets/") or not ResourceLoader.exists(path,"Texture2D"): return
	if not result.has(path): result[path] = {}
	if not result[path].has(id): result[path][id] = {"bone":bone,"variant":variant}

static func source_for(unit: String, path: String) -> String:
	if path.length()>270 or not path.begins_with("res://"): return ""
	if not sources.has(unit):
		var art := unit_art(unit)
		if art.is_empty(): return ""
		var allowed := {}
		for source in art:
			allowed[source] = true
			for id in art[source]: allowed[part_key(source,id)] = true
		sources[unit] = allowed
	return path if sources[unit].has(path) else ""

static func original(path: String) -> Image:
	path = base_path(path)
	if originals.has(path):
		return originals[path]
	var texture: Texture2D = preload("res://scripts/rendering/energy_saber.gd").source_texture(path)
	if texture == null:
		return null
	var image := texture.get_image()
	if image == null or image.is_compressed() and image.decompress() != OK:
		return null
	image.convert(Image.FORMAT_RGBA8)
	originals[path] = image
	return image

static func colors_for(path: String) -> Array:
	path = base_path(path)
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
				seen[hex] = []
				result.append(hex)
			seen[hex].append(Vector2i(x,y))
	pixels[path] = seen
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
	colors_for(path)
	for hex in mapping:
		var replacement := Color(str(mapping[hex]))
		for point in pixels[base_path(path)].get(hex, []):
			replacement.a = base.get_pixelv(point).a
			output.set_pixelv(point, replacement)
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

static func scheme_path(unit: String, scheme: String = "default") -> String:
	if scheme == "default":
		return "user://paint_presets/" + unit.validate_filename() + ".json"
	if scheme.is_empty() or not scheme.is_valid_hex_number() or scheme.length() != 16:
		return ""
	return "user://paint_presets/" + unit.validate_filename() + "__" + scheme + ".json"

static func saved_schemes(unit: String) -> Array:
	var result: Array = []
	var dir := DirAccess.open("user://paint_presets/")
	if dir == null:
		return result
	dir.list_dir_begin()
	while true:
		var filename := dir.get_next()
		if filename.is_empty():
			break
		if dir.current_is_dir() or not filename.ends_with(".json"):
			continue
		var scheme := ""
		if filename == unit.validate_filename() + ".json":
			scheme = "default"
		elif filename.begins_with(unit.validate_filename() + "__"):
			scheme = filename.trim_prefix(unit.validate_filename() + "__").trim_suffix(".json")
		if scheme_path(unit, scheme).is_empty():
			continue
		var doc = JSON.parse_string(FileAccess.get_file_as_string(scheme_path(unit, scheme)))
		if doc is Dictionary and str(doc.get("unit", "")) == unit:
			result.append({"id": scheme, "name": str(doc.get("name", "默认方案" if scheme == "default" else scheme)).left(40)})
	dir.list_dir_end()
	return result

static func clear_local(unit: String) -> void:
	for key in local_loaded.keys():
		if str(key).begins_with(unit + "|"):
			local_loaded.erase(key)
			local_textures.erase(key)

static func battle_texture(source: String, image: Image) -> ImageTexture:
	var texture := ImageTexture.create_from_image(image)
	preload("res://scripts/rendering/blade_bounds.gd").prepare_paint(texture, base_path(source), image)
	return texture

static func local_texture(unit: String, path: String, scheme: String = "default", layer: String = "") -> Texture2D:
	if scheme == "none":
		return null
	var cache_key := unit + "|" + scheme
	if not local_loaded.has(cache_key):
		local_loaded[cache_key] = true
		local_textures[cache_key] = {}
		var filename := scheme_path(unit, scheme)
		if not filename.is_empty() and FileAccess.file_exists(filename):
			var document = JSON.parse_string(FileAccess.get_file_as_string(filename))
			if document is Dictionary:
				var maps := document_maps(unit, document)
				for source in maps:
					var image := render(str(source), maps[source])
					if image != null:
						local_textures[cache_key][source] = {"texture":battle_texture(source, image)}
	var textures: Dictionary = local_textures.get(cache_key, {})
	return layer_texture(textures, path, layer)

static func layer_texture(assets: Dictionary, path: String, layer: String, scheme: String = "default") -> Texture2D:
	if scheme == "none" or assets.is_empty(): return null
	var prefix := "" if scheme == "default" else scheme + "|"
	var asset: Dictionary = assets.get(prefix + part_key(path, layer), assets.get(prefix + path, {}))
	return asset.get("texture")
