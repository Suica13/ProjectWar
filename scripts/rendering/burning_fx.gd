extends MultiMeshInstance2D

# One pool under the actors, another for moving fires. Both share one small,
# seamless noise texture. No per-hit animation nodes or world-space burn decals.
enum Kind { HULL, FIELD, EMBER }
const HULL_EMBERS := 3
const FIELD_EMBERS := 12
static var fire_material: ShaderMaterial
var used := 0

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if fire_material == null:
		var noise := FastNoiseLite.new()
		noise.seed = 5971
		noise.frequency = 0.065
		noise.fractal_octaves = 4
		noise.fractal_gain = 0.48
		var tile := noise.get_seamless_image(192, 192)
		fire_material = ShaderMaterial.new()
		fire_material.shader = preload("res://shaders/burning.gdshader")
		fire_material.set_shader_parameter("turbulence", ImageTexture.create_from_image(tile))
	material = fire_material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_2D
	multimesh.use_custom_data = true
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	multimesh.mesh = quad

func begin(capacity: int) -> void:
	used = 0
	if capacity > multimesh.instance_count:
		multimesh.instance_count = maxi(32, nearest_po2(capacity))

func finish() -> void:
	if multimesh.visible_instance_count != used:
		multimesh.visible_instance_count = used

func emit(pose: Transform2D, kind: Kind, time: float, alpha: float, seed: float) -> void:
	multimesh.set_instance_transform_2d(used, pose)
	multimesh.set_instance_custom_data(used, Color(time, alpha, kind, seed))
	used += 1

func sparks(origin: Vector2, radius: float, age: float, fade: float, seed: float, field: bool) -> void:
	var count := FIELD_EMBERS if field else HULL_EMBERS
	for i in count:
		var phase := fposmod(seed + i * 0.618, 1.0)
		var dir := Vector2.from_angle(seed * TAU + i * 2.4)
		var t := fposmod(age * (0.86 + phase * 0.8) + phase, 1.0)
		var rise := Vector2(0.35 * dir.x + 0.1, -0.7 if field else -1.25)
		var pos := dir * (0.30 + 0.60 * phase) + rise * t
		# The initial flash throws incandescent fragments outwards. Later
		# sparks drift upwards from the burning patches with staggered ages.
		if field and age < 0.55:
			t = age / 0.55
			rise = dir
			pos = dir * (0.8 + 0.55 * phase) * t * (2.0 - t)
		var intensity := fade * sin(PI * t)
		if field and age >= 0.55: intensity *= smoothstep(0.55, 0.72, age)
		var length := 2.0 + 4.0 * phase * (1.0 - t)
		var pose := Transform2D(rise.angle(), Vector2(length, 1.6), 0, origin + pos * radius)
		emit(pose, Kind.EMBER, t, intensity, phase)

func attached(actor, point: Vector2, time: float, detailed: bool) -> void:
	var radius := 44.0
	if actor.on_foot():
		radius *= 0.42
	elif actor.motor.vehicle_type == "ship":
		radius *= 3.0
	elif "MA" in actor.model.unit.get("unitTags", []):
		radius *= 2.0
	var seed := fposmod(actor.actor_id * 0.617, 1.0)
	var fade := smoothstep(0.0, 0.28, float(actor.burn_remaining))
	var wind: Vector2 = (-actor.velocity / 550.0).limit_length(0.5)
	var center := point + (wind + Vector2.UP * 0.28) * radius
	var pose := Transform2D(Vector2.RIGHT * radius * 1.5, Vector2(-wind.x, 1.65 - wind.y) * radius, center)
	emit(pose, Kind.HULL, fposmod(time, 16.0), fade, seed)
	if detailed: sparks(center, radius, time, fade, seed, false)

func ground(center: Vector2, radius: float, age: float, duration: float, detailed: bool) -> void:
	var fade := smoothstep(0.0, 0.65, duration - age)
	var seed := fposmod(center.x * 0.013 + center.y * 0.017, 1.0)
	emit(Transform2D(0.0, Vector2.ONE * radius * 1.5, 0, center), Kind.FIELD, age, fade, seed)
	if detailed: sparks(center, radius, age, fade, seed, true)
