extends RefCounted
## Keys are original texture paths shared by kits. Values are [width,height,
## row-major pixel indices]. An empty explicit mask turns off auto detection.
const BAKED := "res://data/presentation/led_masks.json"
const MANUAL := "res://data/presentation/led_overrides.json"
static var entries: Dictionary = {}
static var loaded := false

static func read(path: String):
	if not FileAccess.file_exists(path): return {}
	return JSON.parse_string(FileAccess.get_file_as_string(path))

static func prepare() -> void:
	if loaded: return
	entries = {}
	for path in [BAKED,MANUAL]:
		var data = read(path)
		if data is Dictionary: entries.merge(data,true)
		else: push_error("Invalid LED masks: " + path)
	# JSON numbers are floats. Array.has/erase require the same type as the
	# integer pixel indices produced by editor clicks.
	for path in entries.keys():
		var row = entries[path]
		if not row is Array or row.size() != 3 or not row[2] is Array:
			entries.erase(path)
			continue
		for i in row[2].size(): row[2][i] = int(row[2][i])
	loaded = true

static func points(path: String, size: Vector2i) -> Array:
	prepare()
	var row = entries.get(path)
	if not row is Array or row.size()!=3 or row[0]!=size.x or row[1]!=size.y or not row[2] is Array: return []
	return row[2]

static func write(path: String, data: Dictionary) -> Error:
	if not OS.has_feature("editor"): return ERR_UNAUTHORIZED
	var temp := path + ".tmp"
	var file := FileAccess.open(temp,FileAccess.WRITE)
	if file == null: return FileAccess.get_open_error()
	var ok := file.store_string(JSON.stringify(data,"",true)+"\n")
	file.close()
	if not ok: return ERR_FILE_CANT_WRITE
	var result := DirAccess.rename_absolute(ProjectSettings.globalize_path(temp),ProjectSettings.globalize_path(path))
	if result == OK: loaded = false
	return result
