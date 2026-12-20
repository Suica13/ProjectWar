extends Control

const TITLES := {
	"baseDamageScore": "主基地损伤",
	"killScore": "敌机击破",
	"baseScore": "主基地摧毁",
	"assistScore": "助攻",
	"captureScore": "据点占领",
}
const SIZES := [23, 20, 17, 15]
const CENTERS := [14, 42, 67, 89]
const LIFETIME := 2.5
const SLIDE := 0.18
const FADE := 0.4
var rows: Array[Dictionary] = []

func add_score(event: String, points: int) -> void:
	rows.push_front({"text": tr(TITLES[event]) + "  +%d" % points, "age": 0.0})
	if rows.size() > SIZES.size(): rows.pop_back()
	queue_redraw()

func advance(delta: float, deploying: bool) -> void:
	if rows.is_empty(): return
	var animate: bool = rows[0].age < SLIDE or rows.back().age + delta >= LIFETIME - FADE
	for row in rows:
		row.age += delta
	while not rows.is_empty() and rows.back().age >= LIFETIME:
		rows.pop_back()
	visible = not deploying and not rows.is_empty()
	if animate: queue_redraw()

func _draw() -> void:
	if rows.is_empty(): return
	var font := get_theme_default_font()
	var slide := 1.0 - smoothstep(0.0, SLIDE, float(rows[0].age))
	for i in rows.size():
		var row := rows[i]
		var previous_y: float = CENTERS[i - 1] if i > 0 else 0
		var y := lerpf(CENTERS[i], previous_y, slide)
		var pixels: int = SIZES[i]
		var baseline := roundf(y + (font.get_ascent(pixels) - font.get_descent(pixels)) * 0.5)
		var alpha := clampf((LIFETIME - row.age) / FADE, 0, 1)
		if i == 0: alpha *= 1.0 - slide
		var point := Vector2(0, baseline)
		draw_string_outline(font, point, row.text, HORIZONTAL_ALIGNMENT_CENTER, size.x, pixels, 3, Color(0.02, 0.07, 0.1, alpha * 0.85))
		draw_string(font, point, row.text, HORIZONTAL_ALIGNMENT_CENTER, size.x, pixels, Color(1, 1, 1, alpha))
