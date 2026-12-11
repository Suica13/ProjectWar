extends TextureRect
var unit_id := ""
func _get_drag_data(_position: Vector2):
 if not Catalog.index.has(unit_id): return null
 var icon := TextureRect.new();icon.texture=texture;icon.custom_minimum_size=Vector2(64,64);icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;icon.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
 preload("res://scripts/ui/unit_portrait_frame.gd").apply(icon)
 set_drag_preview(icon)
 return {"unit_id":unit_id}
