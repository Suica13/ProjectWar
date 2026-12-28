extends RefCounted

const MAX_COLORS := 1024
const MAX_MAP_BYTES := 20000
static func mapping_hash(mapping: Dictionary) -> String:
	var keys: Array = mapping.keys()
	keys.sort()
	var lines := PackedStringArray()
	for key in keys:
		lines.append(str(key) + "=" + str(mapping[key]))
	return "\n".join(lines).sha256_text()


static func valid_hex(value: String) -> bool:
	return value.length() == 6 and value.is_valid_hex_number()

static func filter_mapping(colors, candidate) -> Dictionary:
	if not candidate is Dictionary or candidate.size() > MAX_COLORS:
		return {}
	if JSON.stringify(candidate).length() > MAX_MAP_BYTES:
		return {}
	var available := {}
	for hex in colors:
		available[hex] = true
	var result := {}
	for key in candidate:
		var old_hex := str(key).trim_prefix("#").to_lower()
		var new_hex := str(candidate[key]).trim_prefix("#").to_lower()
		if valid_hex(old_hex) and valid_hex(new_hex) and available.has(old_hex) and old_hex != new_hex:
			result[old_hex] = new_hex
	return result
