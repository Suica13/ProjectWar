extends Node2D
## One pulse, timed by the same animation clock that switches the visor.
const Paints = preload("res://scripts/network/unit_paints.gd")
const STARTUP := 0.55
const EYE_STARTUP := 0.08
const EXHAUST_START := 0.85
const DURATION := 0.22

static var glow: GradientTexture2D
static var additive: CanvasItemMaterial

var sensor: Sprite2D
var center := Vector2.ZERO
var tint := Color.TRANSPARENT
var intensity := 0.0
var start := 0.0

func _init(delay: float) -> void:
	if glow == null:
		# Shared soft falloff. Add light to the lens without covering its artwork.
		var ramp := Gradient.new()
		ramp.offsets = PackedFloat32Array([0.0,0.18,0.42,0.7,1.0])
		ramp.colors = PackedColorArray([Color.WHITE,Color(1,1,1,0.82),Color(1,1,1,0.38),Color(1,1,1,0.09),Color(1,1,1,0)])
		glow = GradientTexture2D.new()
		glow.gradient = ramp
		glow.fill = GradientTexture2D.FILL_RADIAL
		glow.fill_from = Vector2(0.5,0.5)
		glow.fill_to = Vector2(1.0,0.5)
		additive = CanvasItemMaterial.new()
		additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = additive
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	start = delay
	z_index = 175
	hide()

func locate(visual) -> bool:
	var eye: bool = visual.sprites.has("Eye") and visual.sprites.Eye.visible
	var layer := "Eye" if eye else "Head"
	sensor = visual.sprites.get(layer)
	if sensor == null or not sensor.visible: return false
	var path: String = visual.last_texture_paths.get(layer, "")
	var off_path: String = visual.last_texture_paths.get("Head_Close", "")
	if path.is_empty() or not eye and (off_path.is_empty() or path == off_path): return false
	# Use the cached source pair for the mask. Do not read back a whole atlas.
	var source := Paints.original(path)
	if source == null: return false
	var off: Image = null if eye else Paints.original(off_path)
	if not eye and (off == null or off.get_size() != source.get_size()): return false
	var painted := sensor.texture.get_image() if sensor.texture is ImageTexture else null
	if painted == null or painted.get_size() != source.get_size(): painted = source
	var total := 0.0
	var rgb := Vector3.ZERO
	for y in source.get_height():
		for x in source.get_width():
			var pixel := source.get_pixel(x,y)
			if pixel.a <= 0: continue
			var light := pixel.v if eye else pixel.v - off.get_pixel(x,y).v
			if light < 0.15: continue
			var color := painted.get_pixel(x,y)
			var weight := light * light * color.a * color.v
			center += (Vector2(x,y) + Vector2(0.5,0.5)) * weight
			rgb += Vector3(color.r,color.g,color.b) * weight
			total += weight
	if total <= 0.0: return false
	center = center / total - Vector2(source.get_size()) * 0.5
	rgb /= total
	var sample := Color(rgb.x,rgb.y,rgb.z)
	tint = Color.from_hsv(sample.h, sample.s * 0.85, 1.0)
	return true

func sample_pose(visual, age: float) -> bool:
	var t := (age - start) / DURATION
	if t >= 1.0 or visual.dead: return false
	if t < 0.0: return true
	if sensor == null and not locate(visual): return false
	if not sensor.visible: return false
	position = sensor.transform * center
	intensity = smoothstep(0.0, 0.24, t) * (1.0 - smoothstep(0.24, 1.0, t))
	show()
	queue_redraw()
	return true

func _draw() -> void:
	var radius := 4.0 + 1.8 * intensity
	var halo := Vector2(radius, radius * 1.15)
	var glint := Vector2(1.35, radius * 1.45)
	draw_texture_rect(glow, Rect2(-halo, halo * 2), false, Color(tint, 0.28 * intensity))
	draw_texture_rect(glow, Rect2(-glint, glint * 2), false, Color(tint, 0.15 * intensity))
