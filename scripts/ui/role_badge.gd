@tool
extends Control
@export var role := "general":
 set(value): role = value; queue_redraw()
static var symbol_font := SystemFont.new()
# In battle, keep symbol atlas reads in their own Z band after all badge
# backgrounds. The menu and editor use the ordinary single control.
var split_symbol := false
var _symbol := RID()

func _exit_tree() -> void:
 if _symbol.is_valid():
  RenderingServer.free_rid(_symbol)
  _symbol = RID()

func _ready():
 if custom_minimum_size == Vector2.ZERO: custom_minimum_size = Vector2(26, 26)
 if symbol_font.font_names.is_empty(): symbol_font.font_names = PackedStringArray(["Segoe UI Symbol", "Noto Sans Symbols 2"])
func _draw():
 var factor := minf(size.x,size.y)/26.0
 draw_set_transform(Vector2.ZERO,0,Vector2.ONE*factor)
 var styles := {"general": ["✂︎", "76baff", "173e67"], "support": ["✋︎", "91efb3", "1c503a"], "raid": ["✊︎", "ff9298", "5d2935"], "normal": ["●", "c7d2dc", "344451"]}
 var spec: Array = styles.get(role, styles.normal)
 if split_symbol:
  # A one-pixel centred stroke, expressed as three fill rectangles.
  draw_rect(Rect2(0,0,26,26), Color(spec[2]))
  draw_rect(Rect2(0.5,0.5,25,25), Color(spec[1]))
  draw_rect(Rect2(1.5,1.5,23,23), Color(spec[2]))
  if not _symbol.is_valid():
   _symbol = RenderingServer.canvas_item_create()
   RenderingServer.canvas_item_set_parent(_symbol, get_canvas_item())
   RenderingServer.canvas_item_set_use_parent_material(_symbol, true)
   RenderingServer.canvas_item_set_z_index(_symbol, 1)
  else:
   RenderingServer.canvas_item_clear(_symbol)
  var general := role == "general"
  var origin := Vector2(13,13)*factor if general else Vector2.ZERO
  RenderingServer.canvas_item_add_set_transform(_symbol, Transform2D(-PI/4 if general else 0.0, Vector2.ONE*factor, 0.0, origin))
  symbol_font.draw_string(_symbol, Vector2(-10,7) if general else Vector2(3,20), spec[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(spec[1]))
  return
 draw_rect(Rect2(Vector2.ZERO, Vector2(26, 26)), Color(spec[2])); draw_rect(Rect2(Vector2.ONE, Vector2(24, 24)), Color(spec[1]), false)

 if role == "general": draw_set_transform(Vector2(13, 13)*factor, -PI / 4, Vector2.ONE*factor); draw_string(symbol_font, Vector2(-10, 7), spec[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(spec[1]))
 else: draw_string(symbol_font, Vector2(3, 20), spec[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(spec[1]))
