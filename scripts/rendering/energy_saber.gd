extends RefCounted
## Frame 1 has an emitter at y=47, followed by the stationary grip.
const SHADER := preload("res://shaders/energy_saber.gdshader")
const EXTEND_TIME := 0.15
const MAX_BEND := 0.80 # maximum tip tangent angle, in radians
const ROOT_Y := 12.0
const LENGTH := 47.0
const STEPS := 16
const TRAIL_STEPS := 4
static var grip_material: ShaderMaterial
static var quads: Array = []

var sprite: Sprite2D
var strip := Polygon2D.new()
var material := ShaderMaterial.new()
var sheet: Texture2D
var start: float
var last_time: float
var axis: Vector2
var shape := Vector2.ZERO
var centers := PackedVector2Array()
var points := PackedVector2Array()

static func supports(path: String) -> bool:
	return path == "res://assets/shared/equipment/EF_BeamSaber.png" or path == "res://assets/shared/equipment/Common_ArmBeamSaber.png"

func _init(layer: Sprite2D, now: float) -> void:
	sprite = layer
	start = now
	last_time = now
	axis = -layer.global_transform.y.normalized()
	if grip_material == null:
		grip_material = ShaderMaterial.new()
		grip_material.shader = SHADER
		for i in STEPS:
			var j := i * 2
			quads.append(PackedInt32Array([j, j + 1, j + 3, j + 2]))
	sprite.material = grip_material
	material.shader = SHADER
	material.set_shader_parameter("strip", true)
	strip.material = material
	strip.hide()
	strip.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.add_child(strip)
	centers.resize(STEPS + 1)
	points.resize(2 * (STEPS + 1))
	_bind_sheet()

func _bind_sheet() -> void:
	sheet = sprite.texture
	var origin := Vector2(20, 0)
	if sheet is AtlasTexture:
		origin += sheet.region.position
		strip.texture = sheet.atlas
	else:
		strip.texture = sheet
	var texcoords := PackedVector2Array()
	for i in STEPS + 1:
		var row := LENGTH * (1.0 - float(i) / STEPS)
		texcoords.append(origin + Vector2(0, row))
		texcoords.append(origin + Vector2(20, row))
	strip.uv = texcoords
	strip.polygons = quads

func detach() -> void:
	if sprite.material == grip_material: sprite.material = null
	strip.hide()
	strip.queue_free()

func sample(now: float, swinging: bool) -> void:
	if sprite.texture != sheet: _bind_sheet()
	var dt := now - last_time
	if dt <= 0.0: return
	var transform := sprite.global_transform
	var next := -transform.y.normalized()
	var extension := smoothstep(0.0, EXTEND_TIME, now - start)
	var turn := axis.angle_to(next)
	var bend := 0.0
	# Ignore pose snaps and long gaps in off-screen animation.
	if dt < 0.14 and absf(turn) < 1.65:
		var speed := absf(turn) / dt
		var limit := MAX_BEND if swinging else 0.045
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
	var center := Vector2(0, ROOT_Y)
	var step_length := LENGTH * shape.x / STEPS
	var normal := Vector2.RIGHT
	for i in STEPS + 1:
		var t := float(i) / STEPS
		var next := Vector2.from_angle(shape.y * t * (0.36 + 0.64 * t))
		if i > 0:
			var middle := (normal + next).normalized()
			center += Vector2(middle.y, -middle.x) * step_length
		normal = next
		centers[i] = center
		points[i * 2] = center - normal * 10.0
		points[i * 2 + 1] = center + normal * 10.0
	strip.polygon = points
	strip.visible = shape.x > 0.0
	material.set_shader_parameter("energy", Vector2(shape.x, absf(shape.y) / MAX_BEND))

func trail_curve() -> PackedVector2Array:
	var curve := PackedVector2Array()
	var world := sprite.global_transform
	for i in TRAIL_STEPS + 1:
		curve.append(world * centers[STEPS - roundi(float(i * STEPS) / TRAIL_STEPS)])
	return curve
