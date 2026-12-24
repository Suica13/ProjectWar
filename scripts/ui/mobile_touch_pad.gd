@tool
extends Control
const Art = preload("res://scripts/ui/battle_touch_art.gd")
@export var caption := "":
	set(value): caption=value; queue_redraw()
@export var joystick := false
var pressed := false
var stage_two := false
var knob := Vector2.ZERO

func _ready() -> void: mouse_filter=Control.MOUSE_FILTER_IGNORE

func _draw() -> void:
	if name == "auto_lock":
		var center := size/2
		var tint := Art.CYAN if pressed else Art.ICE
		draw_circle(center,center.x-2,Color("064350d9") if pressed else Color("04192399"))
		Art.ring(self,center,center.x-3,tint,2)
		Art.label(self,caption,center-Vector2(0,7),size.x-10,14,tint)
		var track := center + Vector2(0,9)
		draw_line(track-Vector2(10,0),track+Vector2(10,0),tint if pressed else Color("637884"),6,true)
		draw_circle(track+Vector2(9 if pressed else -9,0),5,Color.WHITE,true,-1,true)
		return
	if not joystick:
		Art.action(self,str(name),caption,pressed)
		return
	var center := size/2
	var radius := minf(center.x,center.y)-3
	var tint := Art.AMBER if stage_two else Art.CYAN
	draw_circle(center,radius,Color("04192350"))
	Art.ring(self,center,radius,Art.ICE,2.2)
	for i in 4:
		draw_set_transform(center,i*PI/2)
		var x := radius-12
		Art.stroke(self,[Vector2(x-8,-8),Vector2(x,0),Vector2(x-8,8)],Art.ICE,2.6)
	draw_set_transform(Vector2.ZERO,0)
	var handle := center+knob.limit_length()*radius*0.54
	draw_circle(handle,radius*0.46,Color("072333b0"))
	Art.ring(self,handle,radius*0.46,tint,2.8)
	Art.label(self,"推进" if stage_two else caption,handle,radius*0.84,17,Art.ICE)

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED: queue_redraw()
