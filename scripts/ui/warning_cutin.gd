extends Label
const ICON=preload("res://assets/ui/generated/warning.png")
var age:=0.0
func _process(delta:float) -> void:
	if not visible: age=0;return
	age+=delta
	modulate.a=0.65+0.35*(0.5+0.5*sin(age*TAU/1.1))
func _draw() -> void:
	var tint:=get_theme_color("font_color")
	var side:=18.0
	draw_texture_rect(ICON,Rect2(Vector2(3,(size.y-side)/2),Vector2.ONE*side),false,tint)
	draw_texture_rect(ICON,Rect2(Vector2(size.x-side-3,(size.y-side)/2),Vector2.ONE*side),false,tint)
