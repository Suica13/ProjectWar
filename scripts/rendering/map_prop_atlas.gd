extends RefCounted
## Small props share one texture binding. Terrain pages and authored sprite
## sheets stay separate. Keep a one-pixel clamp border for linear filtering.
const SIZE := 512
const LIMIT := 128
var page: ImageTexture
var regions := {}
var reduced_sheets := {}

## Cache each coarser grid once per map. Reducing the whole sheet preserves
## frame indices when every cell is divisible by the requested sample pitch.
func reduce_sheet(sprite: Sprite2D, pitch: int) -> void:
	var source := sprite.texture
	var size := Vector2i(source.get_size())
	if pitch <= 1 or size.x % (sprite.hframes * pitch) or size.y % (sprite.vframes * pitch): return
	if not reduced_sheets.has(source): reduced_sheets[source] = {}
	var variants: Dictionary = reduced_sheets[source]
	if not variants.has(pitch):
		var image := source.get_image()
		if not image or (image.is_compressed() and image.decompress() != OK): return
		image.resize(size.x / pitch, size.y / pitch, Image.INTERPOLATE_NEAREST)
		variants[pitch] = ImageTexture.create_from_image(image)
	sprite.texture = variants[pitch]
	sprite.scale *= pitch
	sprite.offset /= pitch

func prepare(items: Array) -> void:
	var pending := {}
	for item in items:
		if item.has("atlasCell") or item.has("buildingId") and str(item.buildingId).begins_with("hq-"): continue
		for path in [item.file, item.get("destroyedFile", "")]:
			if not path or pending.has(path): continue
			var file: String = "res://assets/" + path
			if ResourceLoader.exists(file):
				var texture := load(file) as Texture2D
				if texture and maxi(texture.get_width(), texture.get_height()) <= LIMIT:
					pending[path] = texture
	if pending.is_empty(): return
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var x := 1
	var y := 1
	var row := 0
	var files := pending.keys()
	files.sort_custom(func(a, b): return pending[a].get_height() > pending[b].get_height())
	for file in files:
		var source: Image = pending[file].get_image()
		if not source or source.is_compressed() and source.decompress() != OK: continue
		source.convert(Image.FORMAT_RGBA8)
		var size := source.get_size()
		if x + size.x >= SIZE:
			x = 1
			y += row + 2
			row = 0
		if y + size.y >= SIZE: continue
		image.blit_rect(source, Rect2i(Vector2i.ZERO, size), Vector2i(x, y))
		# Copy edges including the corners. Never sample an adjacent prop.
		for side in [0, 1]:
			image.blit_rect(source, Rect2i(side*(size.x-1), 0, 1, size.y), Vector2i(x-1+side*(size.x+1), y))
			image.blit_rect(image, Rect2i(x-1, y+side*(size.y-1), size.x+2, 1), Vector2i(x-1, y-1+side*(size.y+1)))
		var region := AtlasTexture.new()
		region.region = Rect2(x, y, size.x, size.y)
		regions[file] = region
		row = maxi(row, size.y)
		x += size.x+2
	if regions.is_empty(): return
	page = ImageTexture.create_from_image(image)
	for region in regions.values(): region.atlas = page

func texture(file: String) -> Texture2D:
	return regions[file] if regions.has(file) else load("res://assets/" + file)

func batch_canopy(parent: Node2D, items: Array) -> MeshInstance2D:
	if page == null: return null
	var vertices := PackedVector2Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	for item in items:
		if not item.get("canopy", false): continue
		# Fall back as a group to keep authored overlap order.
		if item.has("buildingId") or item.has("atlasCell") or not regions.has(item.file): return null
		var rect: Rect2 = regions[item.file].region
		var size := Vector2(item.width, item.height)
		var pivot := Vector2(item.get("pivotX", 0.5), item.get("pivotY", 0.5))
		var transform := Transform2D(item.get("angle", 0.0), Vector2(item.x, item.y))
		var first := vertices.size()
		for corner in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
			vertices.append(transform * ((corner - pivot) * size))
			uv.append((rect.position + corner * rect.size) / SIZE)
		for index in [0, 1, 2, 0, 2, 3]: indices.append(first + index)
	if vertices.is_empty(): return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var canopy := MeshInstance2D.new()
	canopy.mesh = mesh
	canopy.texture = page
	canopy.z_index = 2
	parent.add_child(canopy)
	return canopy
