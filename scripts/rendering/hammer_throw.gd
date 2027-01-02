extends Node2D
## Swing the equipped, painted sprite around the moving wrist. Its bone and
## the muzzle stay at the grip so the release uses the ordinary shot path.
const CLIP := "EF_SHM_Throw"
const ID := "EF_SHM"
var ball: Sprite2D
var windup: float
var palm: Vector2
var arm: Sprite2D
var phase := 0.0
var radius := 0.0

func _init(sprite: Sprite2D, weapon: Dictionary, sprites: Dictionary) -> void:
	ball = sprite
	# sample() receives attack_time in source seconds, already advanced at shootingSpeed.
	var delay := float(weapon.tuning.windup)
	var point: Dictionary = weapon.muzzle.get("point", {})
	palm = Vector2(point.get("x",0),point.get("y",0))
	arm = sprites.get(weapon.muzzle.get("layer",""))
	windup = maxf(delay, 0.001)
	z_index = sprite.z_index - 1
	hide()

func reset() -> void:
	ball.offset = Vector2.ZERO
	hide()

func sample(active: bool, age: float) -> void:
	if not active or not ball.visible or age >= windup:
		if visible: reset()
		return
	# Lift, accelerate through two full turns, then draw taut for release.
	var t := clampf((age / windup - 0.16) / 0.84, 0.0, 1.0)
	phase = TAU * 2.0 * (t * (0.72 + 0.28 * t))
	radius = 22.0 * smoothstep(0.0, 0.19, t) * (1.0 - smoothstep(0.89, 1.0, t))
	position = arm.transform * palm if arm != null else ball.position
	ball.offset = ball.transform.affine_inverse() * (position + Vector2.from_angle(phase) * radius)
	show()
	queue_redraw()

func grip() -> Vector2:
	return arm.to_global(palm) if arm != null else ball.global_position

func _draw() -> void:
	if radius < 0.5: return
	var tip := Vector2.from_angle(phase) * radius
	draw_line(Vector2.ZERO, tip, Color("222735"), 1.8)
	draw_dashed_line(Vector2.ZERO, tip, Color("b2b9c4"), 0.95, 1.7)
	for i in 9:
		var a := phase - i * 0.23
		var fade := 1.0 - i / 9.0
		draw_arc(Vector2.ZERO, radius, a - 0.23, a, 4, Color(0.76,0.87,1.0,0.54 * fade), 3.3 * fade, true)
		draw_arc(Vector2.ZERO, radius + 4.0, a - 0.23, a, 4, Color(1.0,0.83,0.52,0.62 * fade), 0.75, true)

static func draw_flight(canvas: Node2D, origin: Vector2, tip: Vector2, direction: Vector2, progress: float) -> void:
	# Short steel links with a dark edge remain legible on both snow and space.
	canvas.draw_line(origin, tip, Color("171c26"), 4.5, true)
	canvas.draw_line(origin, tip, Color("687182"), 2.8, true)
	canvas.draw_dashed_line(origin, tip, Color("c1c6d0"), 1.6, 5.5)
	var length := minf(origin.distance_to(tip), 132.0)
	if length < 5 or progress <= 0: return
	var normal := direction.orthogonal()
	for side in [-1,1]:
		var edge: Vector2 = normal * side
		var lead := tip + edge * 14.0
		var tail := tip - direction * length
		canvas.draw_colored_polygon(PackedVector2Array([lead, lead - edge*12, tail + edge*4]), Color(0.71,0.84,1.0,0.29 * progress))
		canvas.draw_line(lead, tail + edge * 4, Color(0.92,0.96,1.0,0.76 * progress), 2.1, true)
		canvas.draw_line(tip + edge * 19, tip - direction * length * 0.57 + edge * 15, Color(1,0.75,0.38,0.83 * progress), 1.5, true)
