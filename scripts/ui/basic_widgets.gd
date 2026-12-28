extends RefCounted

static func label(text: String, font_size := 14):
 var node := Label.new(); node.text = text; node.add_theme_font_size_override("font_size", font_size)
 node.size_flags_horizontal = Control.SIZE_EXPAND_FILL; node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
 return node
static func button(text: String, action: Callable):
 var node := Button.new(); node.text = text; node.custom_minimum_size.y = 36
 node.pressed.connect(action); return node
static func style(color := "102733", border := "3c6576"):
 var box := StyleBoxFlat.new(); box.bg_color = Color(color); box.border_color = Color(border); box.set_border_width_all(1)
 box.content_margin_left = 9; box.content_margin_right = 9; box.content_margin_top = 7; box.content_margin_bottom = 7
 return box
