extends Button
@export var read_only=false
@export var font_size=12
func _ready():
 custom_minimum_size.y=30;clip_text=true
 add_theme_font_size_override("font_size",font_size)
 var style=preload("res://scripts/ui/menu_widgets.gd").style("173b49","54818f")
 style.content_margin_top=4;style.content_margin_bottom=4
 add_theme_stylebox_override("normal",style)
 if read_only:
  mouse_filter=Control.MOUSE_FILTER_IGNORE;focus_mode=Control.FOCUS_NONE
  add_theme_stylebox_override("hover",style);add_theme_stylebox_override("pressed",style)
 else:mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
