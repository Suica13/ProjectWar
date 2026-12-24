extends Node2D
## Client-side scenery. No bodies, gameplay RNG, replicated state or projectile queries.
const WRECK_PIECES := 10
const CROPS := [
	Rect2(22, 402, 70, 76), Rect2(70, 454, 54, 54), Rect2(122, 408, 40, 51),
	Rect2(31, 502, 46, 47), Rect2(100, 484, 76, 70), Rect2(398, 405, 105, 89),
	Rect2(510, 417, 47, 43), Rect2(424, 509, 44, 42), Rect2(484, 472, 79, 79)
]
const ATLAS := preload("res://assets/maps/ORBITAL_FRONT_3BASE/orbital.png")
class Scrap:
	var point: Vector2
	var velocity: Vector2
	var angle: float
	var spin: float
	var rect: Rect2
	var size: Vector2
	var radius: float
	var tint: Color

var pieces: Array[Scrap] = []
var nearby: Array = []
var world
var extent: Vector2
var view: Rect2
var starlight := ShaderMaterial.new()
var age := 0.0

func setup(battle, map: Dictionary) -> void:
	world = battle
	world.city.structure_loss.connect(scatter_wreck)
	extent = Vector2(map.width, map.height)
	texture_filter = TEXTURE_FILTER_NEAREST
	var rng := RandomNumberGenerator.new()
	rng.seed = 710927
	# One draw for all distant stars, with independent phase, period and intensity.
	var stars := MultiMeshInstance2D.new()
	stars.name = "DistantStars"
	var batch := MultiMesh.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	batch.mesh = quad
	batch.transform_format = MultiMesh.TRANSFORM_2D
	batch.use_custom_data = true
	batch.instance_count = 3950
	for i in batch.instance_count:
		var pos := extent * Vector2(rng.randf(), rng.randf())
		var width := rng.randf_range(2.1, 4.2)
		batch.set_instance_transform_2d(i, Transform2D(0, Vector2.ONE * width, 0, pos))
		batch.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), 1))
	stars.multimesh = batch
	starlight.shader = preload("res://shaders/orbital_stars.gdshader")
	stars.material = starlight
	stars.show_behind_parent = true
	add_child(stars)
	for i in 360:
		var piece := Scrap.new()
		piece.point = extent * Vector2(rng.randf(), rng.randf())
		# Slightly denser in the diagonal break, with an open approach to each base.
		if i % 3 == 0:
			piece.point.y = clampf(extent.y * (1.0 - piece.point.x / extent.x) + rng.randf_range(-1350,1350), 120, extent.y-120)
		piece.rect = CROPS[rng.randi_range(0, CROPS.size()-1)]
		piece.size = piece.rect.size * rng.randf_range(0.42, 0.83)
		piece.radius = piece.size.length() * 0.28
		piece.angle = rng.randf_range(0, TAU)
		piece.spin = rng.randf_range(-0.15, 0.15)
		piece.velocity = Vector2.from_angle(rng.randf_range(0, TAU)) * rng.randf_range(3, 12)
		piece.tint = Color(0.81,0.87,0.96,rng.randf_range(0.62,0.9))
		pieces.append(piece)

# Use the same lightweight motion and push response as the ambient debris.
# Destruction is already replicated, so no per-fragment network events are needed.
func scatter_wreck(building: Dictionary) -> void:
	if building.headquarters or not building.has("hulls"): return
	var center: Vector2 = building.body.position
	var rng := RandomNumberGenerator.new()
	rng.seed = int(building.index) + 83217
	var phase := rng.randf_range(0,TAU)
	for i in WRECK_PIECES:
		var piece := Scrap.new()
		var direction := Vector2.from_angle(phase + TAU * i / WRECK_PIECES + rng.randf_range(-0.18,0.18))
		piece.point = world.city.building_contact(building, center + direction * rng.randf_range(40,175))
		piece.rect = CROPS[rng.randi_range(0, CROPS.size()-1)]
		piece.size = piece.rect.size * rng.randf_range(0.52,0.92)
		piece.radius = piece.size.length() * 0.28
		piece.angle = rng.randf_range(0,TAU)
		piece.spin = rng.randf_range(1.2,3.6) * (-1 if i%2 else 1)
		piece.velocity = direction * rng.randf_range(210,415)
		piece.tint = Color(0.85,0.88,0.98,0.93)
		pieces.append(piece)
	queue_redraw()

func _process(delta: float) -> void:
	if world.suspended or world.ended: return
	advance(minf(delta, 0.08))

func advance(delta: float) -> void:
	age += delta
	starlight.set_shader_parameter("age", age)
	var span: Vector2 = get_viewport_rect().size / world.camera.zoom
	view = Rect2(world.camera.get_screen_center_position() - span * 0.5, span).grow(180)
	nearby.clear()
	for actor in world.actors:
		if actor.hp > 0 and not actor.awaiting_deployment and actor.entry_remaining <= 0 and view.has_point(actor.position):
			nearby.append(actor)
	var drag := exp(-delta * 0.82)
	for piece in pieces:
		piece.point += piece.velocity * delta
		piece.angle += piece.spin * delta
		if piece.velocity.length_squared() > 144.0: piece.velocity *= drag
		if absf(piece.spin) > 0.15: piece.spin *= drag
		if piece.point.x < -64 or piece.point.x > extent.x + 64:
			piece.point.x = wrapf(piece.point.x, -64, extent.x + 64)
		if piece.point.y < -64 or piece.point.y > extent.y + 64:
			piece.point.y = wrapf(piece.point.y, -64, extent.y + 64)
		if not view.has_point(piece.point): continue
		for actor in nearby:
			var offset: Vector2 = piece.point - actor.position
			var reach: float = sqrt(actor.hit_radius_squared) + piece.radius
			if offset.length_squared() >= reach * reach: continue
			var normal := offset.normalized() if not offset.is_zero_approx() else Vector2.RIGHT
			var closing: Vector2 = actor.velocity - piece.velocity
			var impulse := maxf(0.0, closing.dot(normal))
			piece.point = actor.position + normal * reach
			piece.velocity += normal * minf(420.0, impulse * 1.2 + 28.0)
			piece.spin = clampf(piece.spin + normal.cross(closing) * 0.007, -2.6, 2.6)
	queue_redraw()

func _draw() -> void:
	for piece in pieces:
		if not view.has_point(piece.point): continue
		draw_set_transform(piece.point, piece.angle)
		draw_texture_rect_region(ATLAS, Rect2(-piece.size * 0.5, piece.size), piece.rect, piece.tint)
