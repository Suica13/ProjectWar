@tool
extends Control
@export var role := "general":
 set(value): role = value; queue_redraw()
static var symbol_font := SystemFont.new()
func _ready():
 if custom_minimum_size == Vector2.ZERO: custom_minimum_size = Vector2(26, 26)
 if symbol_font.font_names.is_empty(): symbol_font.font_names = PackedStringArray(["Segoe UI Symbol", "Noto Sans Symbols 2"])
func _draw():
 var factor := minf(size.x,size.y)/26.0
 draw_set_transform(Vector2.ZERO,0,Vector2.ONE*factor)
 var styles := {"general": ["✂︎", "76baff", "173e67"], "support": ["✋︎", "91efb3", "1c503a"], "raid": ["✊︎", "ff9298", "5d2935"], "normal": ["●", "c7d2dc", "344451"]}
 var spec: Array = styles.get(role, styles.normal)
 draw_rect(Rect2(Vector2.ZERO, Vector2(26, 26)), Color(spec[2])); draw_rect(Rect2(Vector2.ONE, Vector2(24, 24)), Color(spec[1]), false)

 if role == "general": draw_set_transform(Vector2(13, 13)*factor, -PI / 4, Vector2.ONE*factor); draw_string(symbol_font, Vector2(-10, 7), spec[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(spec[1]))
 else: draw_string(symbol_font, Vector2(3, 20), spec[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(spec[1]))
