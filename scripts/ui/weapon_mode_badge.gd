extends Control
const Modes = preload("res://scripts/core/cannon_modes.gd")
## Draw over the icon, independent of the ammo fill shader and its clipping.
var mode := -1

func set_mode(value:int):
	if mode==value: return
	mode = value
	visible = mode>=0
	queue_redraw()

func _draw():
	draw_badge(self,Rect2(Vector2.ZERO,size),mode)

static func draw_badge(canvas:CanvasItem,rect:Rect2,value:int):
	if value<0: return
	var tint := Color("ffcf74") if value==1 else Color("8ae8ff")
	if value==Modes.HIGH_OUTPUT: tint = Color("ff94cc")
	var loop := rect.position+Vector2(12,rect.size.y*0.25)
	var arrow := rect.position+Vector2(12,rect.size.y*0.75)
	canvas.draw_arc(loop,5.0,0.4,5.7,18,tint,1.7,true)
	canvas.draw_colored_polygon(PackedVector2Array([loop+Vector2(6,0),loop+Vector2(0,-2),loop+Vector2(6,-6)]),tint)
	if value==Modes.HIGH_OUTPUT:
		canvas.draw_colored_polygon(PackedVector2Array([arrow+Vector2(1,-8),arrow+Vector2(-6,1),arrow+Vector2(-1,1),arrow+Vector2(-3,8),arrow+Vector2(6,-2),arrow+Vector2(1,-2),arrow+Vector2(4,-8)]),tint)
	elif value==Modes.SABER:
		canvas.draw_line(arrow+Vector2(-5,5),arrow+Vector2(6,-6),tint,2.5,true)
		canvas.draw_line(arrow+Vector2(-6,0),arrow+Vector2(0,6),tint,2,true)
	elif value==1:
		canvas.draw_arc(arrow+Vector2(0,3),8.0,PI,TAU-0.28,16,tint,2,true)
		canvas.draw_colored_polygon(PackedVector2Array([arrow+Vector2(9,6),arrow+Vector2(3,1),arrow+Vector2(10,-1)]),tint)
	else:
		canvas.draw_line(arrow-Vector2(9,0),arrow+Vector2(5,0),tint,2,true)
		canvas.draw_colored_polygon(PackedVector2Array([arrow+Vector2(10,0),arrow+Vector2(3,-5),arrow+Vector2(3,5)]),tint)
