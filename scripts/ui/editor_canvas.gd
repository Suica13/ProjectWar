@tool
extends Control
## Logical canvas for 1920x1080 at the existing 150% UI density.
@export var editor_canvas_size := Vector2(1280, 720):
 set(value):
  editor_canvas_size = value
  if Engine.is_editor_hint(): size = value
func _ready():
 if Engine.is_editor_hint(): set_deferred("size", editor_canvas_size)
