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
const ChargeAura := preload("res://scripts/rendering/saber_charge.gd")
var charge_aura: ChargeAura
var reverse_aura: ChargeAura
var centers := PackedVector2Array()
var trail_points := PackedVector2Array()
var points := PackedVector2Array()

const PINK := "res://assets/shared/equipment/EF_BeamSaber.png"
const YELLOW := "res://assets/shared/equipment/EF_BeamSaber_Yellow.png"
const ARM := "res://assets/shared/equipment/Common_ArmBeamSaber.png"
const BLUE := "res://assets/shared/equipment/EF_BeamSaber_Blue.png"
const GREEN := "res://assets/shared/equipment/EF_BeamSaber_Green.png"
static var styled_sheets := {}

# Each profile specifies a frame size, then one or two emitter-to-tip segments
# and their half-widths. Only the luminous portions move, regardless of paint.
const PROFILES := {
	"EF_BeamLancer_ModeA.png":[Vector2(100,140),Vector4(45.5,54,45.5,11),3.5,Vector4(52.5,52,52.5,10),3.5],
	"EF_BeamLancer_ModeB.png":[Vector2(100,100),Vector4(47,32.5,0,32.5),3.5,Vector4(41,39.5,0,39.5),3.5],
	"EF_BeamLancer_S.png":[Vector2(82,84),Vector4(38,25,3,25),4.0,Vector4(32,32.5,2,32.5),3.5],
	"ZN_YMS_15_BeamSaber.png":[Vector2(25,65),Vector4(12.5,53,12.5,6),7.5],
	"ZN_MS_15B_BeamLance.png":[Vector2(25,120),Vector4(12.5,72,12.5,7),10.0],
	"ZN_MS_15B_BeamLance_P.png":[Vector2(25,120),Vector4(12.5,72,12.5,7),10.0],
	"ZN_YMS_15E_Lance_1.png":[Vector2(25,120),Vector4(9.5,47,9.5,26),1.5,Vector4(15.5,47,15.5,26),1.5],
	"EF_BeamPickaxe.png":[Vector2(25,40),Vector4(12.5,32,12.5,9),6.5],
	"EF_BeamDagger.png":[Vector2(18,27),Vector4(5.5,22,18,9.5),7.5],
	"Common_ArmBeamSaber_XL.png":[Vector2(20,200),Vector4(9.5,115,9.5,41),5.5],
	"FA_78NT_1_EF_BeamSaber.png":[Vector2(20,100),Vector4(9.5,62,9.5,18),8.5],
}
var profile: Array = []
var edges: Array[Dictionary] = []

const TWIN_SHEETS := ["res://assets/shared/equipment/ZN_TwinBeamSword.png", "res://assets/shared/equipment/ZN_TwinBeamSword_Pink.png"]

static func supports(path: String) -> bool:
	return path in [PINK,YELLOW,GREEN,BLUE,ARM] or PROFILES.has(path.get_file()) or path.get_file() in ["EF_BeamJavelin.png", "ZN_TwinBeamSword.png", "ZN_TwinBeamSword_Pink.png"]

static func deployed(path: String, layer: Sprite2D) -> bool:
	if not layer.visible or layer.texture == null or not supports(path): return false
	if PROFILES.has(path.get_file()):
		return layer.frame == (0 if layer.hframes==1 else 1) and layer.texture.get_size()/Vector2(layer.hframes,1) == PROFILES[path.get_file()][0]
	if layer.frame != 1: return false
	match path.get_file():
		"EF_BeamJavelin.png": return layer.hframes == 2 and layer.texture.get_size() == Vector2(36, 80)
		"ZN_TwinBeamSword.png", "ZN_TwinBeamSword_Pink.png": return layer.hframes == 2 and layer.texture.get_size() == Vector2(60, 120)
	return layer.hframes == 5

# Resolve the legacy sheet before atlas packing and paint mapping. Both keep
# the original resource ID and grip, but use the same blade profile and core.
static func source_texture(path: String) -> Texture2D:
	if path not in [YELLOW,GREEN,BLUE,ARM]: return load(path)
	if styled_sheets.has(path): return styled_sheets[path]
	var sheet_image := (load(path) as Texture2D).get_image()
	var master := (load(PINK) as Texture2D).get_image()
	if sheet_image.is_compressed(): sheet_image.decompress()
	if master.is_compressed(): master.decompress()
	sheet_image.convert(Image.FORMAT_RGBA8)
	for y in int(LENGTH):
		for x in range(20, 40):
			var pixel := master.get_pixel(x, y)
			var light := clampf((pixel.g - 0.388) / 0.612, 0.0, 1.0)
			if path != ARM:
				var tint := Color("fff237" if path == YELLOW else ("47adff" if path == BLUE else "37ff70")).lerp(Color.WHITE, light)
				tint.a = pixel.a
				pixel = tint
			sheet_image.set_pixel(x, y, pixel)
	# An arm emitter has no detachable handle, including on frame zero.
	if path == ARM:
		sheet_image.fill_rect(Rect2i(0,0,20,70),Color.TRANSPARENT)
		sheet_image.fill_rect(Rect2i(20,47,20,23),Color.TRANSPARENT)
	var styled := ImageTexture.create_from_image(sheet_image)
	styled.set_meta("source_file", path)
	styled_sheets[path] = styled
	return styled

func _init(layer: Sprite2D, now: float, path: String, age := 0.0) -> void:
	sprite = layer
	source_path = path
	profile = PROFILES.get(path.get_file(),[])
	if profile.size()>3: reverse_strip = Polygon2D.new()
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
	if profile.is_empty() and not grips.has(grip):
		var fixed := ShaderMaterial.new()
		fixed.shader = SHADER
		fixed.set_shader_parameter("grip", grip)
		grips[grip] = fixed
	if profile.is_empty(): grip_material = grips[grip]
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
	extension_age = age
	shape.x = smoothstep(0.0, EXTEND_TIME, age)
	_bind_sheet()

func _attach(mesh: Polygon2D, shader: ShaderMaterial) -> void:
	shader.shader = SHADER
	shader.set_shader_parameter("strip", true)
	shader.set_shader_parameter("span", -length_px if mesh == reverse_strip else length_px)
	shader.set_shader_parameter("head", javelin)
	if source_path.get_file() == "Common_ArmBeamSaber_XL.png":
		shader.set_shader_parameter("xl_arm", true)
	shader.set_shader_parameter("twin", reverse_strip != null and profile.is_empty())
	shader.set_shader_parameter("flow_phase", fposmod(float(mesh.get_instance_id() % 997) * 0.618034, 1.0))
	mesh.material = shader
	mesh.hide()
	mesh.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.add_child(mesh)

func _bind_sheet() -> void:
	sheet = sprite.texture
	mirrored = sprite.flip_h
	if not profile.is_empty():
		_bind_profile()
		return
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

func _bind_profile() -> void:
	var size: Vector2 = profile[0]
	var flip := Vector2(-1 if mirrored else 1,1)
	var origin := Vector2(size.x*sprite.frame,0)
	if sheet is AtlasTexture: origin += sheet.region.position
	var key := source_path + ("#left" if mirrored else "#right")
	var fixed := ShaderMaterial.new() if not grips.has(key) else grips[key] as ShaderMaterial
	if not grips.has(key):
		fixed.shader = SHADER
		fixed.set_shader_parameter("radii",Vector2(profile[2],profile[4] if profile.size()>3 else 0.0))
	edges.clear()
	for n in range(1,profile.size(),2):
		var data: Vector4 = profile[n]
		var width: float = profile[n+1]
		var base := Vector2(data.x,data.y)
		var tip := Vector2(data.z,data.w)
		var forward := base.direction_to(tip)
		var root := (base-size*0.5)*flip
		var end := (tip-size*0.5)*flip
		var mesh := strip if n==1 else reverse_strip
		if not grips.has(key):
			fixed.set_shader_parameter("edge_a" if n==1 else "edge_b",Vector4(root.x,root.y,end.x,end.y))
		mesh.position = root
		mesh.rotation = Vector2.UP.angle_to(forward*flip)
		mesh.texture = sheet.atlas if sheet is AtlasTexture else sheet
		var shader := mesh.material as ShaderMaterial
		shader.set_shader_parameter("direction",forward)
		shader.set_shader_parameter("emitter",origin+base)
		shader.set_shader_parameter("span",base.distance_to(tip))
		var uv := PackedVector2Array()
		var side := Vector2(-forward.y, forward.x) * width * flip.x
		for i in STEPS+1:
			var row := origin+base.lerp(tip,float(i)/STEPS)
			uv.append(row-side)
			uv.append(row+side)
		mesh.uv = uv
		mesh.polygons = quads
		edges.append({"mesh":mesh,"length":base.distance_to(tip),"width":width})
	grips[key] = fixed
	grip_material = fixed
	sprite.material = fixed
	if shape.x>0: _rebuild()

func detach() -> void:
	if sprite.material == grip_material:
		sprite.material = null
		sprite.use_parent_material = inherited_material
	strip.hide()
	strip.queue_free()
	if reverse_strip != null:
		reverse_strip.hide()
		reverse_strip.queue_free()

func sample(now: float, swinging: bool, interrupted := false, charge_fx := Vector2(0,-1)) -> void:
	if sprite.texture != sheet or mirrored != sprite.flip_h: _bind_sheet()
	var powered := not interrupted and charge_fx.x > 0
	var was_powered := charge_aura != null and charge_aura.visible
	if powered or was_powered:
		if charge_aura == null:
			charge_aura = ChargeAura.new()
			strip.add_child(charge_aura)
			var color: Color = _blade_color()
			charge_aura.tint_edge(color)
			if reverse_strip != null:
				reverse_aura = ChargeAura.new()
				reverse_strip.add_child(reverse_aura)
				reverse_aura.tint_edge(color)
		charge_aura.visible = powered
		if reverse_aura != null: reverse_aura.visible = powered
	var dt := now - last_time
	# Hit reactions and death restart the pose clock. Never rewind an equipped blade.
	if dt < 0.0:
		last_time = now
		dt = 0.0
	if dt == 0.0 and not interrupted and powered == was_powered: return
	extension_age = minf(EXTEND_TIME, extension_age + dt)
	var transform := sprite.global_transform
	var next := -transform.y.normalized()
	var extension := smoothstep(0.0, EXTEND_TIME, extension_age)
	var turn := axis.angle_to(next)
	var bend := 0.0
	# Keep a raised blade straight even when the pilot turns. A released
	# slash still has normal blade inertia. Ignore snaps and off-screen gaps.
	if not interrupted and (swinging or not powered) and dt > 0.0 and dt < 0.14 and absf(turn) < 1.65:
		var speed := absf(turn) / dt
		var limit := (0.30 if javelin or not profile.is_empty() else MAX_BEND) if swinging else 0.045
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
	if powered:
		charge_aura.update_charge(centers if edges.size()<2 else edges[0].spine,now,charge_fx)
		if reverse_aura != null: reverse_aura.update_charge(centers,now,charge_fx)

func _blade_color() -> Color:
	var prepared: Dictionary = sprite.texture.get_meta(&"painted_blade_bounds",{})
	if prepared.has(sprite.hframes):
		var sample: Dictionary = prepared[sprite.hframes][sprite.frame]
		if sample.has("color"): return sample.color
	const Bounds = preload("res://scripts/rendering/blade_bounds.gd")
	Bounds.prepare()
	var key := source_path+":"+str(sprite.hframes)+":"+str(sprite.frame)
	var rgba = Bounds.entries.get(key,{}).get("color")
	if rgba != null: return Color(rgba[0],rgba[1],rgba[2])
	if "Yellow" in source_path or source_path.ends_with("/ZN_TwinBeamSword.png"): return Color("ffce36")
	if source_path == BLUE: return Color("47adff")
	if "Green" in source_path: return Color("57ff96")
	return Color("ff359e")

func _rebuild() -> void:
	if not profile.is_empty():
		for edge in edges:
			var mesh: Polygon2D = edge.mesh
			_geometry(Vector2.ZERO,edge.length,edge.width)
			if edges.size()>1 and mesh==strip: edge.spine = centers.duplicate()
			mesh.polygon = points
			mesh.visible = shape.x > 0.0
			(mesh.material as ShaderMaterial).set_shader_parameter("energy", Vector2(shape.x,absf(shape.y)/MAX_BEND))
		return
	_geometry(Vector2(0,grip.x),length_px,half_width)
	strip.polygon = points
	strip.visible = shape.x > 0.0
	var energy := Vector2(shape.x, absf(shape.y) / MAX_BEND)
	material.set_shader_parameter("energy", energy)
	if reverse_strip != null:
		reverse_strip.polygon = points
		reverse_strip.visible = strip.visible
		(reverse_strip.material as ShaderMaterial).set_shader_parameter("energy", energy)

func _geometry(center: Vector2, span: float, width: float) -> void:
	# Integrate the tangent of a fixed-length blade. Deflection builds gradually
	# towards the tip. The original sheet supplies its pixel profile and paint.
	var step_length := span * shape.x / STEPS
	var normal := Vector2.RIGHT
	for i in STEPS + 1:
		var t := float(i) / STEPS
		var next := Vector2.from_angle(shape.y * t * (0.36 + 0.64 * t))
		if i > 0:
			var middle := (normal + next).normalized()
			center += Vector2(middle.y, -middle.x) * step_length
		normal = next
		centers[i] = center
		points[i * 2] = center - normal * width
		points[i * 2 + 1] = center + normal * width

func trail_curve(reverse := false) -> PackedVector2Array:
	if trail_points.is_empty(): trail_points.resize(TRAIL_STEPS + 1)
	if not profile.is_empty():
		var mesh := reverse_strip if reverse else strip
		var vertices := mesh.polygon
		if vertices.is_empty(): return PackedVector2Array()
		for i in TRAIL_STEPS+1:
			var row := 2*(STEPS-roundi(float(i*STEPS)/TRAIL_STEPS))
			trail_points[i] = mesh.to_global((vertices[row]+vertices[row+1])*0.5)
		return trail_points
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
