extends Control
var preview: Control
func _draw() -> void:
 if preview == null or not preview.show_bones: return
 for id in preview.unit.get("skeleton", {}):
  var p = preview.point(preview.world_bones[id])
  var parent = preload("res://scripts/core/unit_rig.gd").parent_name(preview.unit.skeleton[id])
  if preview.world_bones.has(parent):
   draw_line(preview.point(preview.world_bones[parent]), p, Color("51a1b7"), 1.5, true)
  var active = id == preview.selected
  var color = Color("ffcf65") if active else Color("61c9d7")
  draw_circle(p, 6 if active else 3, color)
  if active:
   draw_arc(p, 11, 0, TAU, 24, color, 1.5, true)
   draw_string(ThemeDB.fallback_font, p + Vector2(14, -10), id, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, color)
