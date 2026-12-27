extends Control

const TITLES := {
	"baseDamageScore": "主基地损伤",
	"killScore": "敌机击破",
	"friendlyLoss": "误击友军",
	"baseScore": "主基地摧毁",
	"assistScore": "助攻",
	"buildScore": "工事建成",
	"repairScore": "修理友军",
	"structureScore": "工事摧毁",
	"structureAssistScore": "工事助攻",
	"captureScore": "据点占领",
}
const SIZES := [23, 20, 17, 15]
const CENTERS := [14, 42, 67, 89]
const LIFETIME := 2.5
const SLIDE := 0.18
const FADE := 0.4
var rows: Array[Dictionary] = []

func add_score(event: String, points: float) -> void:
	var title := tr(TITLES[event])
	var value := ("+" if points >= 0 else "") + preload("res://scripts/core/battle_budget.gd").amount_text(points)
	rows.push_front({"text": title + "  " + value, "title": title, "value": value, "age": 0.0})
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
		var title_width := font.get_string_size(row.title, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
		var value_width := font.get_string_size(row.value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
		var point := Vector2(roundf((size.x - title_width - value_width - 12) / 2), baseline)
		var accent := Color("ffce68") if i == 0 else Color("92e8ff")
		accent.a = alpha
		var outline := Color(0.01, 0.04, 0.08, alpha * 0.92)
		if i == 0:
			var end := size.x - point.x
			draw_line(Vector2(point.x - 24, y), Vector2(point.x - 9, y), accent, 2)
			draw_line(Vector2(end + 9, y), Vector2(end + 24, y), accent, 2)
		draw_string_outline(font, point, row.title, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, 4, outline)
		draw_string(font, point, row.title, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, Color(1, 1, 1, alpha))
		point.x += title_width + 12
		draw_string_outline(font, point, row.value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, 4, outline)
		draw_string(font, point, row.value, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, accent)
