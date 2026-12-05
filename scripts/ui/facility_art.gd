@tool
extends Control
@export var facility_id := "hq"
var layers: Array = []
func _ready():
 var data = JSON.parse_string(FileAccess.get_file_as_string("res://data/menu_reference.json"))
 for source in data.facilities.get(facility_id, {}).get("layers", []):
  var layer: Dictionary = source.duplicate(); layer.texture = load(layer.src); layers.append(layer)
 resized.connect(queue_redraw); queue_redraw()
func _draw():
 if layers.is_empty(): return
 var bounds := Rect2(); var first := true
 for layer in layers:
  var extent: Vector2 = layer.texture.get_size() * float(layer.scale)
  var rect := Rect2(Vector2(layer.x, layer.y) - extent / 2, extent)
  if first: bounds = rect; first = false
  else: bounds = bounds.merge(rect)
 var zoom := minf(size.x * 0.88 / bounds.size.x, size.y * 0.83 / bounds.size.y)
 for layer in layers:
  var extent: Vector2 = layer.texture.get_size() * float(layer.scale) * zoom
  draw_texture_rect(layer.texture, Rect2(size / 2 + (Vector2(layer.x, layer.y) - bounds.get_center()) * zoom - extent / 2, extent), false)
