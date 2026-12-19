extends Control
var values: Array = [0, 0, 0, 0, 0, 0]
func _ready(): resized.connect(queue_redraw); tooltip_text = "原作基准：RX-78-2 × 3 = 100"
func _draw():
 var center := size / 2; var radius := maxf(20, minf(size.x, size.y) * 0.31)
 var font := get_theme_default_font(); var names := ["耐久", "机动", "攻击", "稳定", "防御", "推进"]
 var polygon := PackedVector2Array()
 for level in [0.25, 0.5, 0.75, 1.0]:
  var ring := PackedVector2Array()
  for i in range(7): ring.append(center + Vector2.from_angle(-PI / 2 + i * TAU / 6) * radius * level)
  draw_polyline(ring, Color("315463"), 1, true)
 for i in range(6):
  var dir := Vector2.from_angle(-PI / 2 + i * TAU / 6)
  draw_line(center, center + dir * radius, Color("315463"))
  polygon.append(center + dir * radius * float(values[i]) / 100.0)
  var point := center + dir * (radius + 20)
  draw_string(font, point - Vector2(35, 2), tr(names[i]), HORIZONTAL_ALIGNMENT_CENTER, 70, 11, Color("83e6ee"))
  draw_string(font, point + Vector2(-8, 13), str(int(values[i])), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("83e6ee"))
 draw_colored_polygon(polygon, Color(0.2, 0.8, 0.85, 0.24)); polygon.append(polygon[0]); draw_polyline(polygon, Color("79e5ed"), 1.5, true)

func _notification(what: int) -> void:
 if what == NOTIFICATION_TRANSLATION_CHANGED: queue_redraw()
