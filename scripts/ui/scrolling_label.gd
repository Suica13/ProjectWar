@tool
extends Control
@export var text: String = "":
 set(value):
  if text == value: return
  text = value; elapsed = 0; tooltip_text = value; queue_redraw()
@export var font_size := 16
@export var vertical_padding := 8
@export var tint := Color("e6f2fa")
var elapsed := 0.0
var scroll_offset := 0.0
func _ready():
 clip_contents = true; mouse_filter = Control.MOUSE_FILTER_PASS
 custom_minimum_size.y = maxf(custom_minimum_size.y, font_size + vertical_padding)
 resized.connect(queue_redraw)
func _display_text() -> String:
 return text if auto_translate_mode == Node.AUTO_TRANSLATE_MODE_DISABLED else tr(text)
func _process(delta):
 if not is_visible_in_tree() or Engine.is_editor_hint(): return
 var width := get_theme_default_font().get_string_size(_display_text(), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
 if width <= size.x: scroll_offset = 0; return
 elapsed += delta
 var travel := (width - size.x + 8) / 30.0
 var phase := fmod(elapsed, travel * 2 + 3.0)
 scroll_offset = clampf((phase - 1.5) * 30, 0, width - size.x + 8) if phase <= travel + 1.5 else clampf((travel * 2 + 3 - phase) * 30, 0, width - size.x + 8)
 queue_redraw()
func _draw():
 var font := get_theme_default_font()
 draw_string(font, Vector2(-scroll_offset, (size.y - font.get_height(font_size)) / 2 + font.get_ascent(font_size)), _display_text(), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, tint)

func _notification(what: int) -> void:
 if what == NOTIFICATION_TRANSLATION_CHANGED: queue_redraw()
