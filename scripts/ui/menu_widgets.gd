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
 if not file.is_empty() and ResourceLoader.exists(file): node.texture = load(file)
 return node
static func stat(parent, title: String, value):
 var panel := PanelContainer.new(); panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL; panel.add_theme_stylebox_override("panel", style())
 var column := VBoxContainer.new(); panel.add_child(column); column.add_child(label(title, 12)); column.add_child(label(number(value), 16)); parent.add_child(panel)
static func equipment_card(title: String, detail: String, art: String, badge: String, action: Callable):
 var node := Button.new(); node.custom_minimum_size = Vector2(0, 72); node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 node.pressed.connect(action); node.tooltip_text = title + "\n" + detail
 var margin := MarginContainer.new(); margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); margin.add_theme_constant_override("margin_left", 10); margin.add_theme_constant_override("margin_right", 10)
 margin.mouse_filter = Control.MOUSE_FILTER_IGNORE; node.add_child(margin)
 var row := HBoxContainer.new(); row.mouse_filter = Control.MOUSE_FILTER_IGNORE; margin.add_child(row)
 row.add_child(icon(art)); var col := VBoxContainer.new(); col.mouse_filter = Control.MOUSE_FILTER_IGNORE; col.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(col)
 var heading = marquee(title, 14); heading.mouse_filter = Control.MOUSE_FILTER_IGNORE; col.add_child(heading)
 var sub = marquee(detail, 11); sub.mouse_filter = Control.MOUSE_FILTER_IGNORE; col.add_child(sub)
 var tag = label(badge, 12); tag.autowrap_mode = TextServer.AUTOWRAP_OFF; tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
 tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
 if badge in ["1", "2", "3", "4", "5", "Q", "盾牌"]:
  tag.size_flags_horizontal = Control.SIZE_SHRINK_END; row.add_child(tag)
 else:
  col.add_child(tag); node.custom_minimum_size.y = 90
 return node
