extends RefCounted
const Marquee = preload("res://scripts/ui/scrolling_label.gd")
static func number(value) -> String:
 if value is float and is_equal_approx(value, round(value)): return str(int(value))
 return str(value)
static func clear(node):
 for child in node.get_children(): node.remove_child(child); child.queue_free()
static func label(text: String, font_size := 14):
 var node := Label.new(); node.text = text; node.add_theme_font_size_override("font_size", font_size)
 node.size_flags_horizontal = Control.SIZE_EXPAND_FILL; node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
 return node
static func marquee(text: String, font_size := 16):
 var node := Marquee.new(); node.text = text; node.font_size = font_size; node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 return node
static func button(text: String, action: Callable):
 var node := Button.new(); node.text = text; node.custom_minimum_size.y = 36
 node.pressed.connect(action); return node
static func style(color := "102733", border := "3c6576"):
 var box := StyleBoxFlat.new(); box.bg_color = Color(color); box.border_color = Color(border); box.set_border_width_all(1)
 box.content_margin_left = 9; box.content_margin_right = 9; box.content_margin_top = 7; box.content_margin_bottom = 7
 return box
static func icon(file: String, dimensions := Vector2(48, 38)):
 var node := TextureRect.new(); node.custom_minimum_size = dimensions; node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
 node.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED; node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST; node.mouse_filter = Control.MOUSE_FILTER_IGNORE
 if not file.is_empty(): node.texture = preload("res://scripts/rendering/unit_texture_atlas.gd").texture(file)
 return node
static func stat(parent, title: String, value):
 var panel = preload("res://scenes/shared/stat_card.tscn").instantiate()
 panel.get_node("Column/Title").text = title
 panel.get_node("Column/Value").text = number(value)
 parent.add_child(panel)
static func equipment_card(title: String, detail: String, art: String, badge: String, action: Callable):
 var node = preload("res://scenes/main_menu/components/equipment_card.tscn").instantiate()
 node.pressed.connect(action); node.tooltip_text = title + "\n" + detail
 node.get_node("Margin/Row/Column/Title").text = title
 node.get_node("Margin/Row/Column/Detail").text = detail
 if not art.is_empty(): node.get_node("Margin/Row/Icon").texture = preload("res://scripts/rendering/unit_texture_atlas.gd").texture(art)
 var compact := badge in ["1", "2", "3", "4", "5", "Q", "盾牌"]
 node.get_node("Margin/Row/Badge").visible = compact
 node.get_node("Margin/Row/Badge").text = badge
 node.get_node("Margin/Row/Column/Extra").visible = not compact
 node.get_node("Margin/Row/Column/Extra").text = badge
 return node
