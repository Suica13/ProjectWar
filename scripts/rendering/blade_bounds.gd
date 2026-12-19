extends RefCounted
## The same threshold and endpoints are used for authored sheets, user paints
## and unbaked editor assets. Baked entries include frames with no trail.
const FILE := "res://data/presentation/blade_bounds.json"
static var entries: Dictionary = {}
static var layouts: Dictionary = {}
static var loaded := false

static func prepare() -> void:
	if loaded: return
	loaded = true
	var data = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	if not data is Dictionary: return
	entries = data
	for key: String in entries:
		var fields := key.rsplit(":", true, 2)
		if fields.size() != 3 or fields[2] != "0": continue
		var path := fields[0].simplify_path()
		if not layouts.has(path): layouts[path] = []
		var frames := int(fields[1])
		if frames > 0 and not layouts[path].has(frames): layouts[path].append(frames)

static func prepare_paint(texture: ImageTexture, file: String, image: Image) -> void:
	prepare()
	# A paint can change both the luminous area and its tint. Keep the small
	# result with this texture, never in the shared source-path cache.
	var path := file.simplify_path()
	if not layouts.has(path): return
	var prepared := {}
	for frames: int in layouts[path]:
		var sheet: Array[Dictionary] = []
		for frame in frames: sheet.append(scan(image, frames, frame))
		prepared[frames] = sheet
	texture.set_meta(&"painted_blade_bounds", prepared)

static func scan(source: Image, frames: int, frame: int) -> Dictionary:
	var width := source.get_width() / frames
	var height := source.get_height()
	var first := Vector2(width, height); var last := Vector2(-1, -1)
	var tint := Color(0, 0, 0, 0); var count := 0
	for y in range(height):
		for x in range(width):
			var pixel := source.get_pixel(x + frame * width, y)
			if pixel.a < 0.4 or maxf(pixel.r, maxf(pixel.g, pixel.b)) < 0.57 or maxf(pixel.r, maxf(pixel.g, pixel.b)) - minf(pixel.r, minf(pixel.g, pixel.b)) < 0.137: continue
			first = first.min(Vector2(x, y)); last = last.max(Vector2(x, y)); tint += pixel; count += 1
	var result := {}
	if count >= 3:
		var middle := (first + last) / 2
		var offset := Vector2(width, height) / 2
		result = {"a": Vector2(middle.x, first.y) - offset, "b": Vector2(middle.x, last.y) - offset, "color": tint / count}
		if last.x - first.x > last.y - first.y: result.a = Vector2(first.x, middle.y) - offset; result.b = Vector2(last.x, middle.y) - offset
	return result
