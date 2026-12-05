from pathlib import Path
root=Path('.')
def write(path,text):
 p=root/path;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(text,encoding='utf-8')
write('scripts/ui/scrolling_label.gd','''@tool
extends Control
@export var text: String = "":
 set(value):
  if text == value: return
  text = value; elapsed = 0; tooltip_text = value; queue_redraw()
@export var font_size := 16
@export var tint := Color("e6f2fa")
var elapsed := 0.0
var scroll_offset := 0.0
func _ready():
 clip_contents = true; mouse_filter = Control.MOUSE_FILTER_PASS
 custom_minimum_size.y = maxf(custom_minimum_size.y, font_size + 8)
 resized.connect(queue_redraw)
func _process(delta):
 if not is_visible_in_tree() or Engine.is_editor_hint(): return
 var width := get_theme_default_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
 if width <= size.x: scroll_offset = 0; return
 elapsed += delta
 var travel := (width - size.x + 8) / 30.0
 var phase := fmod(elapsed, travel * 2 + 3.0)
 scroll_offset = clampf((phase - 1.5) * 30, 0, width - size.x + 8) if phase <= travel + 1.5 else clampf((travel * 2 + 3 - phase) * 30, 0, width - size.x + 8)
 queue_redraw()
func _draw():
 var font := get_theme_default_font()
 draw_string(font, Vector2(-scroll_offset, (size.y - font.get_height(font_size)) / 2 + font.get_ascent(font_size)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, tint)
''')
p=root/'scripts/ui/unit_preview.gd';s=p.read_text('utf-8')
s=s.replace('var config: Dictionary = {}','@export_enum("Formation", "Customization") var context := 0\nvar config: Dictionary = {}')
s=s.replace('visual.rotation = -PI / 2','visual.rotation = -PI / 2\n\tvisual.weapon_slot = int(visual.model.main_slots[1]) if visual.model.main_slots.size() > 1 else 0\n\tvisual.update_pose(0)')
a=s.index('\tvar bounds :=');b=s.index('\tviewport.render_target_update_mode',a)
s=s[:a]+'''\t# The original uses a shared map-cell camera, never per-unit sprite fitting.
\tvar canvas := Vector2(320, 200) if context == 0 else Vector2(640, 300)
\tvar zoom := 1.5 if context == 0 else 1.3
\tvar factor := (minf(canvas.x, canvas.y) - 48.0) / 160.0 * 1.5 * zoom * float(visual.model.unit.get("presentation", {}).get("mapScale", 1))
\tfactor *= minf(size.x / canvas.x, size.y / canvas.y)
\tvar center := Vector2.ZERO
\tvar large: bool = visual.model.unit.get("vehicleController", {}).get("type", "") == "ship" or visual.model.unit.get("unitTags", []).any(func(tag): return tag in ["Ship", "MA", "Large", "LargeUnit", "Transport"])
\tif large:
\t\tvar bounds := Rect2()
\t\tvar first := true
\t\tfor sprite in visual.sprites.values():
\t\t\tif not sprite.visible: continue
\t\t\tvar rect: Rect2 = sprite.get_rect()
\t\t\tfor point in [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]:
\t\t\t\tvar rotated: Vector2 = (sprite.transform * point).rotated(-PI / 2)
\t\t\t\tif first: bounds = Rect2(rotated, Vector2.ZERO); first = false
\t\t\t\telse: bounds = bounds.expand(rotated)
\t\tcenter = bounds.get_center()
\t\tfactor = minf(factor, minf(size.x * 0.74 / maxf(1, bounds.size.x), size.y * 0.68 / maxf(1, bounds.size.y)))
\tvisual.scale = Vector2.ONE * factor
\tvisual.position = size / 2 - center * factor
''' +s[b:]
s=s.replace('"UC 0079 T1"','"UC_0079_T1"')
s+='''
\tvar terrain: Dictionary = visual.model.unit.stats.get("adaptability", {})
\tfor index in range(2):
\t\tvar key := "ground" if index == 0 else "space"
\t\tvar active: bool = float(terrain.get(key, 0)) >= 90 or index == 0 and float(terrain.get("air", 0)) >= 90
\t\tvar rect := Rect2(size - Vector2(106 - index * 52, 28), Vector2(49, 25))
\t\tvar color := Color("9a612e") if index == 0 else Color("704775")
\t\tcolor.a = 0.95 if active else 0.25
\t\tdraw_rect(rect, color); draw_rect(rect, Color("8ca8b8"), false)
\t\tdraw_string(font, rect.position + Vector2(7, 18), "地面" if index == 0 else "宇宙", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE if active else Color("72808d"))
'''
write('scripts/ui/unit_preview.gd',s)
write('scripts/ui/menu_widgets.gd','''extends RefCounted
const Marquee = preload("res://scripts/ui/scrolling_label.gd")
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
 var column := VBoxContainer.new(); panel.add_child(column); column.add_child(label(title, 12)); column.add_child(label(str(value), 16)); parent.add_child(panel)
static func equipment_card(title: String, detail: String, art: String, badge: String, action: Callable):
 var node := Button.new(); node.custom_minimum_size = Vector2(0, 72); node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 node.pressed.connect(action); node.tooltip_text = title + "\\n" + detail
 var margin := MarginContainer.new(); margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); margin.add_theme_constant_override("margin_left", 10); margin.add_theme_constant_override("margin_right", 10)
 margin.mouse_filter = Control.MOUSE_FILTER_IGNORE; node.add_child(margin)
 var row := HBoxContainer.new(); row.mouse_filter = Control.MOUSE_FILTER_IGNORE; margin.add_child(row)
 row.add_child(icon(art)); var col := VBoxContainer.new(); col.mouse_filter = Control.MOUSE_FILTER_IGNORE; col.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(col)
 var heading = marquee(title, 14); heading.mouse_filter = Control.MOUSE_FILTER_IGNORE; col.add_child(heading)
 var sub = marquee(detail, 11); sub.mouse_filter = Control.MOUSE_FILTER_IGNORE; col.add_child(sub)
 var tag = label(badge, 16); tag.size_flags_horizontal = Control.SIZE_SHRINK_END; tag.mouse_filter = Control.MOUSE_FILTER_IGNORE; row.add_child(tag)
 return node
''')