extends RefCounted
## The extended frame has a rigid grip and one or two moving edges.
const SHADER := preload("res://shaders/energy_saber.gdshader")
const EXTEND_TIME := 0.15
const MAX_BEND := 0.80 # maximum tip tangent angle, in radians
const LENGTH := 47.0
const STEPS := 16
const TRAIL_STEPS := 4
# Horizontal centres at the five ribbon samples, from hooked tip to hilt.
# The lower edge's local coordinates are rotated 180 degrees.
const TWIN_FRONT := [-5.5, -1.5, -0.5, -0.5, -0.5]
const TWIN_BACK := [-4.5, -1.0, 0.5, 0.5, 0.5]
static var grips := {}
static var quads: Array = []
var grip_material: ShaderMaterial
var source_path: String
var grip := Vector2(12, 35)
var length_px := LENGTH
var half_width := 10.0
var reverse_strip: Polygon2D
var mirrored := false
var javelin := false

var sprite: Sprite2D
var inherited_material := false
var strip := Polygon2D.new()
var material := ShaderMaterial.new()
var sheet: Texture2D
var extension_age := 0.0
var last_time: float
var axis: Vector2
var shape := Vector2.ZERO
var centers := PackedVector2Array()
var trail_points := PackedVector2Array()
var points := PackedVector2Array()

const PINK := "res://assets/shared/equipment/EF_BeamSaber.png"
const YELLOW := "res://assets/shared/equipment/EF_BeamSaber_Yellow.png"
static var yellow_sheet: ImageTexture

const TWIN_SHEETS := ["res://assets/shared/equipment/ZN_TwinBeamSword.png", "res://assets/shared/equipment/ZN_TwinBeamSword_Pink.png"]

static func supports(path: String) -> bool:
	return path == PINK or path == YELLOW or path == "res://assets/shared/equipment/Common_ArmBeamSaber.png" or path.get_file() in ["EF_BeamJavelin.png", "ZN_TwinBeamSword.png", "ZN_TwinBeamSword_Pink.png"]

static func deployed(path: String, layer: Sprite2D) -> bool:
	if not layer.visible or layer.frame != 1 or layer.texture == null or not supports(path): return false
	match path.get_file():
		"EF_BeamJavelin.png": return layer.hframes == 2 and layer.texture.get_size() == Vector2(36, 80)
		"ZN_TwinBeamSword.png", "ZN_TwinBeamSword_Pink.png": return layer.hframes == 2 and layer.texture.get_size() == Vector2(60, 120)
	return layer.hframes == 5

# Resolve the legacy sheet before atlas packing and paint mapping. Both keep
# the original resource ID and grip, but use the same blade profile and core.
static func source_texture(path: String) -> Texture2D:
	if path != YELLOW: return load(path)
	if yellow_sheet != null: return yellow_sheet
	var sheet_image := (load(path) as Texture2D).get_image()
	var master := (load(PINK) as Texture2D).get_image()
	if sheet_image.is_compressed(): sheet_image.decompress()
	if master.is_compressed(): master.decompress()
	sheet_image.convert(Image.FORMAT_RGBA8)
	for y in int(LENGTH):
		for x in range(20, 40):
			var pixel := master.get_pixel(x, y)
			var light := clampf((pixel.g - 0.388) / 0.612, 0.0, 1.0)
			var yellow := Color("fff237").lerp(Color.WHITE, light)
			yellow.a = pixel.a
			sheet_image.set_pixel(x, y, yellow)
	yellow_sheet = ImageTexture.create_from_image(sheet_image)
	yellow_sheet.set_meta("source_file", path)
	return yellow_sheet

func _init(layer: Sprite2D, now: float, path: String) -> void:
	sprite = layer
	source_path = path
	# Centred sprite coordinates. The pole is rigid, only the head ignites.
	match path.get_file():
		"EF_BeamJavelin.png":
			javelin = true
			grip = Vector2(-6, 40)
			length_px = 27.0
			half_width = 9.0
		"ZN_TwinBeamSword.png", "ZN_TwinBeamSword_Pink.png":
			# Rows 65..81 are the shared hilt. Both edges extend 31 pixels.
			grip = Vector2(5, 22)
			length_px = 31.0
			half_width = 15.0
			reverse_strip = Polygon2D.new()
			reverse_strip.scale = -Vector2.ONE
			reverse_strip.position.y = grip.x + grip.y
	last_time = now
	axis = -layer.global_transform.y.normalized()
	if not grips.has(grip):
		var fixed := ShaderMaterial.new()
		fixed.shader = SHADER
		fixed.set_shader_parameter("grip", grip)
		grips[grip] = fixed
	grip_material = grips[grip]
	if quads.is_empty():
		for i in STEPS:
			var j := i * 2
			quads.append(PackedInt32Array([j, j + 1, j + 3, j + 2]))
	inherited_material = sprite.use_parent_material
	sprite.use_parent_material = false
	sprite.material = grip_material
	_attach(strip, material)
	if reverse_strip != null: _attach(reverse_strip, ShaderMaterial.new())
	centers.resize(STEPS + 1)
	points.resize(2 * (STEPS + 1))
	_bind_sheet()

func _attach(mesh: Polygon2D, shader: ShaderMaterial) -> void:
	shader.shader = SHADER
	shader.set_shader_parameter("strip", true)
	shader.set_shader_parameter("span", -length_px if mesh == reverse_strip else length_px)
	shader.set_shader_parameter("head", javelin)
	shader.set_shader_parameter("twin", reverse_strip != null)
	shader.set_shader_parameter("flow_phase", fposmod(float(mesh.get_instance_id() % 997) * 0.618034, 1.0))
	mesh.material = shader
	mesh.hide()
	mesh.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.add_child(mesh)

func _bind_sheet() -> void:
	sheet = sprite.texture
	mirrored = sprite.flip_h
	var origin := Vector2(half_width * 2.0, sheet.get_height() * 0.5)
	_bind_edge(strip, origin + Vector2.DOWN * grip.x, false)
	if reverse_strip != null: _bind_edge(reverse_strip, origin + Vector2.DOWN * grip.y, true)

func _bind_edge(mesh: Polygon2D, origin: Vector2, reverse: bool) -> void:
	if sheet is AtlasTexture:
		origin += sheet.region.position
		mesh.texture = sheet.atlas
	else:
		mesh.texture = sheet
	var shader := mesh.material as ShaderMaterial
	var axis_x := half_width + (-0.5 if reverse_strip != null else (0.0 if javelin else 0.5))
	shader.set_shader_parameter("emitter", origin + Vector2(axis_x, 0))
	var texcoords := PackedVector2Array()
	var left := 2.0 * half_width if reverse != mirrored else 0.0
	for i in STEPS + 1:
		var row := (length_px if reverse else -length_px) * float(i) / STEPS
		texcoords.append(origin + Vector2(left, row))
		texcoords.append(origin + Vector2(2.0 * half_width - left, row))
	mesh.uv = texcoords
	mesh.polygons = quads

func detach() -> void:
	if sprite.material == grip_material:
		sprite.material = null
		sprite.use_parent_material = inherited_material
	strip.hide()
	strip.queue_free()
	if reverse_strip != null:
		reverse_strip.hide()
		reverse_strip.queue_free()

func sample(now: float, swinging: bool, interrupted := false) -> void:
	if sprite.texture != sheet or mirrored != sprite.flip_h: _bind_sheet()
	var dt := now - last_time
	# Hit reactions and death restart the pose clock. Never rewind an equipped blade.
	if dt < 0.0:
		last_time = now
		dt = 0.0
	if dt == 0.0 and not interrupted: return
	extension_age = minf(EXTEND_TIME, extension_age + dt)
	var transform := sprite.global_transform
	var next := -transform.y.normalized()
	var extension := smoothstep(0.0, EXTEND_TIME, extension_age)
	var turn := axis.angle_to(next)
	var bend := 0.0
	# Ignore pose snaps and long gaps in off-screen animation.
	if not interrupted and dt > 0.0 and dt < 0.14 and absf(turn) < 1.65:
		var speed := absf(turn) / dt
		var limit := (0.30 if javelin else MAX_BEND) if swinging else 0.045
		var target := -signf(turn * transform.determinant()) * limit * smoothstep(1.8, 11.0, speed)
		var rate := 34.0 if absf(target) > absf(shape.y) else 17.0
		bend = lerpf(shape.y, target * extension, 1.0 - exp(-dt * rate))
		if absf(bend) < 0.015: bend = 0.0
	axis = next
	last_time = now
	var updated := Vector2(extension, bend)
	if updated != shape:
		shape = updated
		_rebuild()

func _rebuild() -> void:
	# Integrate the tangent of a fixed-length blade. Deflection builds gradually
	# towards the tip. The original sheet supplies its pixel profile and paint.
	var center := Vector2(0, grip.x)
	var step_length := length_px * shape.x / STEPS
	var normal := Vector2.RIGHT
	for i in STEPS + 1:
		var t := float(i) / STEPS
		var next := Vector2.from_angle(shape.y * t * (0.36 + 0.64 * t))
		if i > 0:
			var middle := (normal + next).normalized()
			center += Vector2(middle.y, -middle.x) * step_length
		normal = next
		centers[i] = center
		points[i * 2] = center - normal * half_width
		points[i * 2 + 1] = center + normal * half_width
	strip.polygon = points
	strip.visible = shape.x > 0.0
	var energy := Vector2(shape.x, absf(shape.y) / MAX_BEND)
	material.set_shader_parameter("energy", energy)
	if reverse_strip != null:
		reverse_strip.polygon = points
		reverse_strip.visible = strip.visible
		(reverse_strip.material as ShaderMaterial).set_shader_parameter("energy", energy)

func trail_curve(reverse := false) -> PackedVector2Array:
	if trail_points.is_empty(): trail_points.resize(TRAIL_STEPS + 1)
	var world := sprite.global_transform
	if reverse: world = world * reverse_strip.transform
	for i in TRAIL_STEPS + 1:
		var row := STEPS - roundi(float(i * STEPS) / TRAIL_STEPS)
		var pos := centers[row]
		if reverse_strip != null:
			var across := (points[row * 2 + 1] - pos) / half_width
			var offset: float = TWIN_BACK[i] if reverse else TWIN_FRONT[i]
			pos += across * (-offset if mirrored else offset)
		trail_points[i] = world * pos
	return trail_points
